# Premium: needed for the private endpoint in stage 10, IP rules and retention.
registry_sku = "Premium"

# Your public IP, so you can push images from the laptop. Same IP as
# 01-foundation.tfvars; update both when it changes. Empty list = public access off.
registry_allowed_ips = ["198.51.100.13"]
