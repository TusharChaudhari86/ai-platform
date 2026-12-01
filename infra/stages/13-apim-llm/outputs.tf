output "llm_endpoint" {
  description = "Base URL callers use; append the Azure OpenAI path, for example /v1/chat/completions."
  value       = "https://${local.names.apim}.azure-api.net/ai/llm"
}
