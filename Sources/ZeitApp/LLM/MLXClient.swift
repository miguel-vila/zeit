import Foundation
import ImageIO
import MLXLMCommon
import MLXLLM
import MLXVLM
import os

private let logger = Logger(subsystem: "com.zeit", category: "MLXClient")

/// Response from MLX model generation
struct MLXResponse {
    let response: String
    let thinking: String?
}

/// MLX-based LLM client for on-device model inference via Apple Silicon.
final class MLXClient: LLMProvider, @unchecked Sendable {
    let modelInfo: MLXModelInfo

    init(modelInfo: MLXModelInfo) {
        self.modelInfo = modelInfo
    }

    // MARK: - Convenience initializers

    /// Create an MLXClient from a config name like "qwen3-vl:4b" or "qwen3:8b"
    convenience init?(configName: String) {
        guard let info = MLXModelManager.modelInfo(forConfigName: configName) else {
            return nil
        }
        self.init(modelInfo: info)
    }

    // MARK: - LLMProvider

    func generate(
        prompt: String,
        temperature: Double? = nil,
        jsonMode: Bool = false
    ) async throws -> String {
        let container = try await MLXModelManager.shared.loadModel(modelInfo)

        let result = try await container.perform { context in
            let input = UserInput(prompt: prompt)
            let lmInput = try await context.processor.prepare(input: input)

            let params = GenerateParameters(
                maxTokens: 2048,
                temperature: Float(temperature ?? 0)
            )

            let genResult = try MLXLMCommon.generate(
                input: lmInput,
                parameters: params,
                context: context
            ) { tokens in
                tokens.count >= 2048 ? .stop : .more
            }

            return genResult.output
        }

        let cleaned = Self.stripChatTemplateTokens(result)
        return cleaned
    }

    // MARK: - LLMProvider (structured)

    func generateStructured(
        prompt: String,
        schema: [String: Any],
        temperature: Double?
    ) async throws -> String {
        let result = try await generateStructuredMLX(prompt: prompt, schema: schema, temperature: temperature)
        return result.response
    }

    // MARK: - Extended Methods

    /// Generate structured output (JSON) — for text models, returning the full MLXResponse
    func generateStructuredMLX(
        prompt: String,
        schema: [String: Any],
        temperature: Double? = nil,
        think: Bool = true
    ) async throws -> MLXResponse {
        let enhancedPrompt = Self.structuredPrompt(prompt, schema: schema)

        let container = try await MLXModelManager.shared.loadModel(modelInfo)

        let result = try await container.perform { context in
            let input = UserInput(prompt: enhancedPrompt)
            let lmInput = try await context.processor.prepare(input: input)

            let params = GenerateParameters(
                maxTokens: 2048,
                temperature: Float(temperature ?? 0)
            )

            let genResult = try MLXLMCommon.generate(
                input: lmInput,
                parameters: params,
                context: context
            ) { tokens in
                tokens.count >= 2048 ? .stop : .more
            }

            return genResult.output
        }

        let cleaned = Self.stripChatTemplateTokens(result)
        let (thinking, response) = Self.separateThinking(from: cleaned)

        // Try to extract just the JSON from the response
        let jsonResponse = Self.extractJSON(from: response)

        return MLXResponse(response: jsonResponse, thinking: thinking)
    }

    /// The text a structured generation gives the model.
    ///
    /// MLX has no native JSON schema enforcement, so the schema is appended to
    /// the prompt as a hint. Keys are sorted so the same schema always reads
    /// the same way.
    static func structuredPrompt(_ prompt: String, schema: [String: Any]) -> String {
        guard let schemaData = try? JSONSerialization.data(withJSONObject: schema, options: .sortedKeys),
              let schemaStr = String(data: schemaData, encoding: .utf8)
        else { return prompt }
        return prompt + "\n\nRespond with valid JSON matching this schema:\n\(schemaStr)"
    }

    /// Generate with vision and thinking enabled (for vision models)
    func generateWithVisionThinking(
        prompt: String,
        imageURLs: [URL],
        temperature: Double? = nil
    ) async throws -> MLXResponse {
        let container = try await MLXModelManager.shared.loadModel(modelInfo)
        let userImages = imageURLs.map { UserInput.Image.url($0) }
        let resizeSize = Self.proportionalResize(for: imageURLs)

        let result = try await container.perform { context in
            let input = UserInput(
                chat: [.user(prompt, images: userImages, videos: [])],
                processing: .init(resize: resizeSize)
            )
            let lmInput = try await context.processor.prepare(input: input)

            let params = GenerateParameters(
                temperature: Float(temperature ?? 0.7)
            )

            let genResult = try MLXLMCommon.generate(
                input: lmInput,
                parameters: params,
                context: context
            ) { tokens in
                tokens.count >= 2048 ? .stop : .more
            }

            return genResult.output
        }

        let cleaned = Self.stripChatTemplateTokens(result)
        let (thinking, response) = Self.separateThinking(from: cleaned)

        return MLXResponse(response: response, thinking: thinking)
    }

    // MARK: - Image Helpers

    /// Compute a proportional resize target from the first image's dimensions (max 1280px longest side).
    private static func proportionalResize(
        for urls: [URL],
        maxDimension: CGFloat = 1280
    ) -> CGSize? {
        guard let firstURL = urls.first,
              let source = CGImageSourceCreateWithURL(firstURL as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let h = props[kCGImagePropertyPixelHeight] as? CGFloat,
              max(w, h) > maxDimension else {
            return nil
        }
        let scale = maxDimension / max(w, h)
        return CGSize(width: round(w * scale), height: round(h * scale))
    }

    // MARK: - Text Cleanup

    /// Strip Qwen chat template tokens that can leak into responses
    private static func stripChatTemplateTokens(_ text: String) -> String {
        var result = text
        let tokens = [
            "<|im_start|>", "<|im_end|>", "<|im_sep|>",
            "<|endoftext|>", "<|fim_prefix|>", "<|fim_middle|>", "<|fim_suffix|>",
        ]
        for token in tokens {
            result = result.replacingOccurrences(of: token, with: "")
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Separate thinking tokens from the actual response.
    /// Qwen3 uses <think>...</think> tags to wrap thinking content.
    private static func separateThinking(from text: String) -> (thinking: String?, response: String) {
        let thinkPattern = #"<think>(.*?)</think>"#
        guard let regex = try? NSRegularExpression(pattern: thinkPattern, options: .dotMatchesLineSeparators) else {
            return (nil, text)
        }

        let range = NSRange(text.startIndex..., in: text)
        var thinkingParts: [String] = []

        regex.enumerateMatches(in: text, range: range) { match, _, _ in
            if let matchRange = match?.range(at: 1),
               let swiftRange = Range(matchRange, in: text) {
                thinkingParts.append(String(text[swiftRange]).trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }

        let response = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let thinking = thinkingParts.isEmpty ? nil : thinkingParts.joined(separator: "\n")
        return (thinking, response)
    }

    /// Extract JSON from a response that may contain surrounding text
    private static func extractJSON(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // If it already looks like JSON, return as-is
        if trimmed.hasPrefix("{") && trimmed.hasSuffix("}") {
            return trimmed
        }

        // Try to find JSON in code blocks
        if let codeBlockRange = trimmed.range(of: "```json\n"),
           let endRange = trimmed.range(of: "\n```", range: codeBlockRange.upperBound..<trimmed.endIndex) {
            return String(trimmed[codeBlockRange.upperBound..<endRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Try to find a JSON object anywhere in the text
        if let start = trimmed.firstIndex(of: "{"),
           let end = trimmed.lastIndex(of: "}") {
            return String(trimmed[start...end])
        }

        return trimmed
    }
}
