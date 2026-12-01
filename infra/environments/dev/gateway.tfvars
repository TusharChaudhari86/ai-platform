# The DEV model deployment allows 1,000 tokens per minute in total, so one
# caller may use all of it.
llm_tokens_per_minute = 1000

# Stand-in for mcp-gateway until it exists: an echo server on AKS behind an
# internal load balancer at a fixed address in snet-aks-system
# (stacks/env/gateway/k8s/echo-stub.yaml, deployed with deploy-stub.sh).
mcp_servers = {
  echo = {
    backend_url = "http://10.20.0.250"
  }
}
