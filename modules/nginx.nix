{
  flake.modules.nixos.nginx =
    {
      config,
      lib,
      pkgs,
      ...
    }:

    {
      services.nginx = lib.mkMerge [
        {
          enable = true;
          clientMaxBodySize = "16M"; # https://github.com/n0099/siye-srv-ops/commit/8b69f433adb3d7cdb5df2a3358583b432222f7db
          n0099 = {
            noWWWDomains = [
              "n0099.com"
              "n0099.net"
              "mcbar.club"
              "simcity.moe"
            ];
            proxyPassByUrl = {
              "z.n0099.net"."/" = "127.0.0.1:9002";
              "simcity.moe"."/" = "127.0.0.1:9003";
              "mcbar.club"."/" = "127.0.0.1:9004";
              "n0099.net"."/v" = "127.0.0.1:9005";
              "n0099.com" = {
                "/tc" = "127.0.0.1:9006";
                "/pma" = "127.0.0.1:9007";
                "/tbm/v1" = "127.0.0.1:9008";
                "/tbm/be" = "127.0.0.1:9009";
                "/tbm" = "127.0.0.1:3001";
                "/rc" = config.containers.email.localAddress;
              };
            }
            // (
              with { inherit (import ../base/toBeFilled/lib.nix lib) readString; };
              let
                container = config.containers.freqtrade;
                host = container.localAddress;
                cfg = container.config.services.freqtrade;
                placeholderPath = ../toBeFilled/freqtrade;
                webserverPort = lib.optionalAttrs (cfg.webserver.enable) {
                  ${placeholderPath + /webserver/domain |> readString}."/" =
                    "${host}:${toString cfg.webserver.listen.port}";
                };
                botPorts =
                  cfg.bot
                  |> lib.filterAttrs (_: config: config.settings ? api_server.listen_port)
                  |> lib.concatMapAttrs (
                    name: config: {
                      ${placeholderPath + /bot/${name}/domain |> readString}."/" =
                        "${host}:${toString config.settings.api_server.listen_port}";
                    }
                  );
              in
              webserverPort // botPorts
            );
          };
        }
        {
          virtualHosts =
            let
              httpErrorPages = {
                extraConfig = lib.concatStringsSep "\n" (
                  [
                    # https://github.com/n0099/httpErrorPage
                    401
                    403
                    404
                    500
                    502
                  ]
                  |> map toString
                  |> map (statusCode: "error_page ${statusCode} /error/${statusCode}.html;")
                );
                root = "/srv/www/n0099.com";
              }
              // genEmptyLocation [ "/error/" ];
              genEmptyLocation = locations: {
                # to allow urls bypass the `location / {}` block
                locations = lib.genAttrs locations (_: { });
              };
              permanentRedirectTo = target: {
                return = "308 ${target}"; # https://stackoverflow.com/questions/42136829/whats-the-difference-between-http-301-and-308-status-codes
                extraConfig = ''
                  # https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-3xx-status-codes.html
                  add_header Cache-Control max-age=${daysToSeconds 7};
                '';
              };
              daysToSeconds = days: days * 24 * 60 * 60 |> toString;
            in
            lib.mkMerge [
              {
                "z.n0099.net" = {
                  locations = {
                    "/".extraConfig = ''
                      # https://zulip.readthedocs.io/en/9.4/production/reverse-proxies.html#nginx-configuration
                      proxy_buffering off;
                    '';
                    "/error/".root = "/srv/www/n0099";
                  };
                  extraConfig = ''
                    error_page 502 /error/502_zulip.html;
                  '';
                };
              }
              {
                "n0099.net" = lib.mkMerge [
                  httpErrorPages
                  {
                    locations = {
                      "/" = permanentRedirectTo "https://n0099.com$request_uri";
                    }
                    // {
                      "= /mc".return = "302 $request_uri/";
                      "/mc/".return = "302 https://mc.n0099.net:44444";
                      "= /mc/3d".return = "302 $request_uri/";
                      "/mc/3d/".return = "302 https://mc.n0099.net:44444/3d/";
                    };
                  }
                ];
              }
              {
                "n0099.com" = lib.mkMerge (
                  [ httpErrorPages ]
                  ++ [
                    (genEmptyLocation [ "= /" ])
                    { locations."/".tryFiles = "$uri $uri/ =404"; }
                  ]
                  ++ [
                    {
                      locations = {
                        "/tbm/v1/".extraConfig = ''
                          add_header Cache-Control 'max-age=${daysToSeconds 365}, immutable';
                        '';
                        "~ '/tbm/imgsrc/([0-9a-f]{40}|[0-9a-f]{24})'" = {
                          # https://github.com/lumina37/aiotieba/pull/63#issuecomment-2447263162
                          proxyPass = "https://imgsrc.baidu.com/forum/pic/item/$1.jpg";
                          recommendedProxySettings = false;
                          extraConfig = ''
                            proxy_set_header Referer https://tieba.baidu.com/;
                          '';
                        };
                        "~ ^/tbm/tbm/([^\\r\\n]*)" = permanentRedirectTo "/tbm/$1"; # temp fix for google seo due to https://github.com/harlan-zw/nuxt-site-config/issues/32
                        "/posts/" = permanentRedirectTo "/tbm$request_uri"; # temp fix for google trying to crawl https://n0099.net/posts/*
                      };
                    }
                  ]
                );
              }
              (lib.genAttrs [ "ft-ws.n0099.com" "ft1.n0099.com" "ft2.n0099.com" ] (_: {
                locations."/".proxyWebsockets = true; # https://www.freqtrade.io/en/stable/rest-api/#message-websocket
              }))
            ];
        }
        {
          additionalModules = [ pkgs.nginxModules.moreheaders ];
          virtualHosts."n0099.com".locations = lib.mkMerge [
            {
              "/live2d/" = {
                index = "index.js";
                extraConfig = ''
                  more_set_headers 'Access-Control-Allow-Origin: https://z.n0099.net';
                '';
              };
              "~ ^/live2d/.+/".extraConfig = ''
                add_header Cache-Control 'max-age=31536000, immutable';
              '';
            }
            {
              "/rc/".extraConfig = ''
                more_set_headers 'X-Frame-Options: SAMEORIGIN'; # https://github.com/roundcube/roundcubemail/issues/6882
              '';
            }
          ];
        }
        {
          appendHttpConfig =
            let
              directives = pkgs.fetchurl {
                url = "https://ip-ranges.amazonaws.com/ip-ranges.json"; # https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/LocationsOfEdgeServers.html
                hash = "sha256-wCFWpBNsP3F3lfQpTjgSh7Eg77PvbuRozSYbed5Z/+M="; # TODO: update it regularly
                nativeBuildInputs = [ pkgs.jq ];
                downloadToTemp = true;
                postFetch = ''
                  jq -r '.prefixes, .ipv6_prefixes | map(select(.service == "CLOUDFRONT" and .region == "GLOBAL")) | map(.ip_prefix // .ipv6_prefix) | map("set_real_ip_from \(.);") | join("\n")' "$downloadedFile" > "$out"
                '';
              };
            in
            ''
              # https://news.ycombinator.com/item?id=30570053
              real_ip_header X-Forwarded-For;
              include ${directives};
            '';
        }
        (
          let
            levelHashes = [
              # TODO: update it regularly
              "sha256-zWo5WQBsohfR3EQKKRNMD5uMLkNVK9coYYwlswys48Y="
              "sha256-POfmkhWe6AfhwvM4T9bJX8q0LHyvh9dOQW+l4/Ys1Ik="
              "sha256-e6UHVPFbJUYwHxw7+AdaF2JkwjF0vk97qrR/o/9wfVw="
              "sha256-AI2QhIFmSW0Bi1sNGRM7MHe3yz1W5zpMltBajgAyLP4="
            ];
            mkGeo =
              level: hash:
              pkgs.fetchurl {
                url = "https://github.com/firehol/blocklist-ipsets/raw/refs/heads/master/firehol_level${toString level}.netset";
                inherit hash;
                postFetch = ''
                  sed -i '
                    /^#/d
                    s/$/ 1;/
                  ' "$out"
                '';
              };
            mkVar = level: "$ip_blocked_by_firehol_level${toString level}";
          in
          {
            appendHttpConfig = ''
              # https://serverfault.com/questions/687033/nginx-use-geo-module-with-allow-deny-directives/811647#811647;
              ${lib.concatImapStrings (level: hash: ''
                geo ${mkVar level} {
                  include ${mkGeo level hash};
                  ${lib.optionalString (level == 1) "delete 172.16.0.0/12;"}
                }
              '') levelHashes}
            '';
            virtualHosts."n0099.com".extraConfig = lib.concatImapStrings (level: _: ''
              if (${mkVar level}) {
                  return 307 https://iplists.firehol.org/?ipset=firehol_level${toString level};
              }
            '') levelHashes;
          }
        )
        {
          appendHttpConfig = ''
            geo $ip_blocked_manually {
                # https://www.abuseipdb.com/check/43.173.173.173
                43.172.85.0/24 1;
                43.172.97.0/24 1;
                43.172.172.0/24 1;
                43.172.183.0/24 1;
                43.172.194.0/23 1;
                43.172.196.0/23 1;
                43.172.198.0/24 1;
                43.173.70.0/24 1;
                43.173.74.0/24 1;
                43.173.76.0/24 1;
                43.173.78.0/24 1;
                43.173.106.0/24 1;
                43.173.108.0/24 1;
                43.173.120.0/24 1;
                43.173.173.0/24 1;
                43.173.174.0/23 1;
                43.173.176.0/22 1;
                43.173.180.0/23 1;
                43.173.182.0/24 1;
                # https://www.abuseipdb.com/check/161.120.188.252
                161.120.161.0/24 1;
                161.120.163.0/24 1;
                161.120.171.0/24 1;
                161.120.172.0/24 1;
                161.120.174.0/23 1;
                161.120.177.0/24 1;
                161.120.178.0/23 1;
                161.120.180.0/22 1;
                161.120.184.0/22 1;
                161.120.188.0/24 1;
                # https://www.abuseipdb.com/check/84.75.155.77
                84.75.148.0/24 1;
                84.75.150.0/24 1;
                84.75.155.0/24 1;
                # https://www.abuseipdb.com/check/145.223.131.52
                145.223.128.0/18 1;
            }
          '';
          virtualHosts."n0099.com" =
            let
              filename = "bomb.br";
              brotliBomb = pkgs.runCommand "brotli-bomb" { nativeBuildInputs = [ pkgs.brotli ]; } ''
                mkdir "$out"
                set +o pipefail # https://github.com/NixOS/nix/issues/3022
                # https://news.ycombinator.com/item?id=14707674
                # https://news.ycombinator.com/item?id=43826798
                yes '<h1>You are receiving this zip bomb as we consider your requesting IP was used by aggressive crawler.</h1>' | head -c 10GiB | brotli -9 > "$out/${filename}"
              '';
            in
            {
              extraConfig = ''
                if ($ip_blocked_manually) {
                    rewrite . /brotli-bomb; # https://nginx.org/r/try_files cannot be placed in `if` context
                }
              '';
              locations."= /brotli-bomb" = {
                alias = brotliBomb;
                tryFiles = "/${filename} =444";
                extraConfig = ''
                  internal;
                  # https://dustri.org/b/serving-a-gzip-bomb-with-caddy.html
                  add_header Content-Encoding br;
                  add_header Content-Type text/html;
                '';
              };
            };
        }
      ];
    };
}
