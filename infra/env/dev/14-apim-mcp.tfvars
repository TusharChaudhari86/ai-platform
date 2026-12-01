# Stand-in for mcp-gateway until it exists: an echo server on AKS behind an
# internal load balancer at a fixed address in snet-aks-system
# (k8s/echo-stub.yaml, deployed with deploy-stub.sh).
mcp_servers = {
  echo = {
    backend_url = "http://10.20.0.250"
  }
}
