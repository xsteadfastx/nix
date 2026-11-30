_: {
  sops = {
    defaultSopsFile = ./secrets.yaml;

    secrets = {
      "paperless-admin-password" = {
        owner = "paperless";
      };
      "paperless-api-token" = {
        owner = "paperless";
      };
      # Same token, separate file for the coding agent's paperless MCP server
      # (owned by marv: the agent runs as marv and cannot read the paperless-owned
      # copy above).
      "mcp-paperless-token" = {
        key = "paperless-api-token";
        owner = "marv";
      };

      # wobcom ollama API bearer token (nginx in front of it since ~2026-11;
      # request one from V_Team AI-Innovation). Read at runtime by the
      # coding-agent model refresh wrapper via `!cat <path>` — never a literal
      # in the nix store. Set it without leaking it into `ps` (sops set takes a
      # JSON-encoded string, hence the quoting):
      #   printf '"%s"' "$TOKEN" | sops set --value-stdin \
      #     hosts/coltrane/secrets.yaml '["ollama-wobcom-token"]'
      "ollama-wobcom-token" = {
        owner = "marv";
      };

      # grafana-viz-mon MCP (monitoring Grafana instance)
      "mcp-grafana-token" = {
        owner = "marv";
      };

      "mcp-grafana-url" = {
        owner = "marv";
      };

      # grafana-viz MCP (second Grafana instance)
      "mcp-grafana-viz-token" = {
        owner = "marv";
      };

      "mcp-grafana-viz-url" = {
        owner = "marv";
      };

      # Permanent YouTrack API token (scope: YouTrack) for the remote MCP server.
      "mcp-youtrack-token" = {
        owner = "marv";
      };

      # YouTrack MCP endpoint URL (<instance>/mcp).
      "mcp-youtrack-url" = {
        owner = "marv";
      };

      # Hemingway MCP: deployed Hemingway API base URL + Caddy basic-auth creds.
      # The bespoke hemingway-mcp wrapper (hosts/coltrane/coding-agent.nix) reads
      # these as HEMINGWAY_SERVICES_API / HEMINGWAY_MCP_USERNAME / HEMINGWAY_MCP_PASSWORD
      # (via the module's *_FILE secret wrapper) and bridges the deployed API's
      # in-process /mcp endpoint (StreamableHTTP) to stdio with mcp-proxy, sending
      # `Authorization: Basic <base64(user:pass)>`.
      "mcp-hemingway-url" = {
        owner = "marv";
      };
      "mcp-hemingway-username" = {
        owner = "marv";
      };
      "mcp-hemingway-password" = {
        owner = "marv";
      };

      # Confluence MCP (sooperset/mcp-atlassian): self-hosted Data Center instance
      # at https://confluence.service.wobcom.de. Data Center auth uses a personal
      # access token (CONFLUENCE_PERSONAL_TOKEN), not email+API-token. Generate it
      # in Confluence (Profile → Personal Access Tokens) and store in sops.
      "mcp-confluence-url" = {
        owner = "marv";
      };
      "mcp-confluence-token" = {
        owner = "marv";
      };

      # GitLab MCP: the official server is the instance's own /api/v4/mcp
      # endpoint (StreamableHTTP), bridged to stdio by mcp-proxy with this
      # token as the Bearer (API_ACCESS_TOKEN). It must be a FINE-GRAINED PAT
      # with the "MCP" tool resource + Execute: GitLab rejects legacy PATs here
      # (403 insufficient_scope, scope=mcp). It additionally needs read
      # permissions on the resources the tools touch, otherwise REST-backed
      # tools fail with insufficient_granular_scope.
      "mcp-gitlab-token" = {
        owner = "marv";
      };

      "gh-token" = {
        owner = "marv";
      };

      # gitwatch push token for ~/permanent/vimwiki (Forgejo access token with
      # repository read+write access). Read by the gitwatch-notes unit's
      # GIT_ASKPASS helper; never written to the Nix store.
      "vimwiki-git-token" = {
        owner = "marv";
        mode = "0400";
      };

      # NetBox MCP (netboxlabs/netbox-mcp-server): read-only REST API access.
      # URL is a secret here too, so both are injected via the *_FILE convention.
      "mcp-netbox-token" = {
        owner = "marv";
      };
      "mcp-netbox-url" = {
        owner = "marv";
      };

      "local-ca-key" = {
        owner = "caddy";
        mode = "0400";
      };
      "local-intermediate-key" = {
        owner = "caddy";
        mode = "0400";
      };
    };
  };
}
