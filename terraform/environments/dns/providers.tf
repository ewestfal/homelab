# Authentication: the API token is read from the CLOUDFLARE_API_TOKEN environment variable
# (injected by `op run`), so it never appears in configuration, variables or state.
# The token needs only Zone > DNS > Edit, limited to the one zone managed here.
provider "cloudflare" {}
