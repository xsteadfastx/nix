_: {
  services.tlsrouter = {
    enable = true;
    routes = {
      "sonic.xsfx.name".backend = "lorelei.ts.xsfx.dev:443";
    };
  };
  networking.firewall.allowedTCPPorts = [ 443 ];
}
