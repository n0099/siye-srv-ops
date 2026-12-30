{
  flake.modules.nixos.x402Facilitator =
    { config, lib, ... }:

    lib.mkMerge [
      (
        let
          host = config.containers.x402.localAddress;
          port = 3000;
        in
        {
          services.nginx.virtualHosts."n0099.com".extraConfig = ''
            js_var $ppc_facilitator_url http://${host}:${toString port};
          '';
          containers.x402.config = {
            networking.firewall.allowedTCPPorts = [ port ];
            systemd.services.x402-facilitator.environment = {
              LISTEN_HOST = host;
              LISTEN_PORT = toString port;
            };
          };
        }
      )
      {
        containers.x402 = lib.mkMerge [
          {
            n0099 = {
              subnetPrefix = "172.16.2.";
              outboundInterface = "ens3";
            };
          }
          (
            let
              path = config.age.secrets."x402.facilitator".path;
            in
            {
              bindMounts.${path}.isReadOnly = true;
              config.systemd.services.x402-facilitator.serviceConfig.EnvironmentFile = path;
            }
          )
          {
            config =
              { pkgs, ... }:

              {
                systemd.services.x402-facilitator = {
                  serviceConfig =
                    let
                      yarn = pkgs.yarn-berry_4;
                      package = pkgs.stdenv.mkDerivation (finalAttrs: {
                        pname = "x402-facilitator";
                        version = "0-unstable-2026-11-29";
                        src = ./facilitator;
                        nativeBuildInputs = [ yarn.yarnBerryConfigHook ];
                        offlineCache = yarn.fetchYarnBerryDeps {
                          inherit (finalAttrs) src;
                          hash = "sha256-fs/j6dXcDV+6F3iCFvOT5P5WpMLJHl/H7lQkfYIkPo0=";
                        };
                        installPhase = ''
                          cp -r . "$out"
                        '';
                      });
                    in
                    {
                      Type = "exec";
                      Restart = "on-failure";
                      WorkingDirectory = package;
                      ExecStart = "${lib.getExe yarn} node ${package}";
                    };
                  environment.NODE_ENV = "production";
                  after = [ "network.target" ];
                  wantedBy = [ "multi-user.target" ];
                };
              };
          }
        ];
      }
    ];
}
