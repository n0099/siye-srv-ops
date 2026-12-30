{
  flake.modules.nixos."x402/nginx" =
    {
      config,
      lib,
      pkgs,
      ...
    }:

    lib.mkMerge [
      {
        age.secrets."x402.nginx".owner = "nginx";
        services.nginx = {
          additionalModules = [ pkgs.nginxModules.njs ];
          appendHttpConfig = ''
            js_shared_dict_zone zone=ppc_nonce:2M timeout=15m evict;
            js_shared_dict_zone zone=ppc_rdns:2M timeout=1h evict;
          '';
          virtualHosts."n0099.com".locations =
            let
              jsSource' = pkgs.applyPatches {
                src = pkgs.fetchFromGitHub {
                  owner = "forgemeshlabs";
                  repo = "pay-per-crawl-js";
                  rev = "20cf95dc6a1b620d9da1160bea4b568ca9f82f75"; # https://github.com/forgemeshlabs/pay-per-crawl-js/commits/main/nginx/pay-per-crawl.js
                  hash = "sha256-US8MpGqdvJRHIvwHZfbz154AqyA3xTh+PiDYtki5k54=";
                };
                patches = [
                  (pkgs.writeText "" ''
                    diff --git a/nginx/pay-per-crawl.js b/nginx/pay-per-crawl.js
                    index 4f9ca1c..2f9ed69 100644
                    --- a/nginx/pay-per-crawl.js
                    +++ b/nginx/pay-per-crawl.js
                    @@ -10,7 +10,7 @@ var USDC = '0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913';
                     var NET_V2 = 'eip155:8453';
                     var NET_V1 = 'base';
                     var TIMEOUT = 300;
                    -var MIN_PRICE = 0.005;
                    +var MIN_PRICE = -Infinity;
                     var ASSET_EXT = /\.(css|js|mjs|map|png|jpe?g|gif|webp|avif|svg|ico|bmp|woff2?|ttf|otf|eot|mp4|webm|mp3|wav|ogg)$/i;
                     var FREE_FILES = ['/robots.txt', '/llms.txt', '/agents.txt', '/favicon.ico'];
                     var SITEMAP_RE = /^\/[a-z0-9_-]*sitemap[a-z0-9_-]*\.xml$/;
                    @@ -474,17 +474,16 @@ function send(r, status, type, body, extra) {
                     }

                     function respond402(r, c, url, reason, detail, rail) {
                    -  var desc = c.siteName + ': one page fetch (HTML)';
                    +  var desc = c.siteName;
                       var env = { x402Version: 2, error: reason || 'Payment required', resource: { url: url, description: desc, mimeType: 'text/html' }, accepts: [reqV2(c)] };
                       var h = {
                    -    'Cache-Control': 'no-store', 'PAYMENT-REQUIRED': b64(JSON.stringify(env)), 'WWW-Authenticate': mppChallenge(c, desc),
                    -    Link: '<' + c.base + '.well-known/x402.json>; rel="describedby"; type="application/json"', 'X-Robots-Tag': 'noindex'
                    +    'Cache-Control': 'no-store', 'PAYMENT-REQUIRED': b64(JSON.stringify(env)), 'WWW-Authenticate': mppChallenge(c, desc)
                       };
                       if (rail === 'mpp' && reason) {
                         return send(r, 402, 'application/problem+json; charset=utf-8', JSON.stringify({ type: 'https://paymentauth.org/problems/' + reason, title: 'Payment Required', status: 402, detail: detail || reason }), h);
                       }
                       var body = { x402Version: 1, error: reason ? 'Payment rejected' : 'Payment required', accepts: [reqV1(c, url, desc)],
                    -    provider: { name: c.siteName, plugin: 'forgemesh-pay-per-crawl' }, docs: { x402: 'https://x402.org', manifest: c.base + '.well-known/x402.json' } };
                    +    provider: { name: c.siteName, plugin: 'forgemesh-pay-per-crawl' }, docs: { x402: 'https://x402.org' } };
                       if (reason) body.invalidReason = reason;
                       return send(r, 402, 'application/json; charset=utf-8', JSON.stringify(body), h);
                     }
                    @@ -503,20 +502,16 @@ function lowerHeaders(r) {
                     }

                     function passThrough(r, c, extra) {
                    -  r.variables.ppc_link = '<' + c.base + '.well-known/x402.json>; rel="describedby"; type="application/json", <' + c.base + 'llms.txt>; rel="llms-txt"; type="text/plain"';
                       if (extra) for (var k in extra) r.variables[k] = extra[k];
                    -  r.internalRedirect('@ppc_origin');
                    +  r.internalRedirect('@originNamedLocation@');
                     }

                     function gate(r) {
                       var c;
                    -  try { c = config(r); } catch (e) { r.error('pay-per-crawl config error: ' + e); return r.internalRedirect('@ppc_origin'); }
                    +  try { c = config(r); } catch (e) { r.error('pay-per-crawl config error: ' + e); return r.internalRedirect('@originNamedLocation@'); }
                       var path = r.uri, method = r.method;
                       var url = c.base.replace(/\/$/, ''') + r.variables.request_uri;

                    -  var d = (method === 'GET' || method === 'HEAD') ? discovery(c, path) : null;
                    -  if (d) return send(r, 200, d.type, d.body, { 'Cache-Control': 'public, max-age=3600', 'Access-Control-Allow-Origin': '*' });
                    -
                       var exempt = (method !== 'GET' && method !== 'HEAD') ||
                         isFreePath(path, c.allow) && !/%2[ef]/i.test(String(r.variables.request_uri).split('?')[0]) ||
                         (!c.gateAssets && ASSET_EXT.test(path));
                    @@ -569,7 +564,7 @@ function gate(r) {
                         });
                       }).catch(function (e) {
                         r.error('pay-per-crawl error, passing through: ' + e); // fail open
                    -    return r.internalRedirect('@ppc_origin');
                    +    return r.internalRedirect('@originNamedLocation@');
                       });
                     }
                  '')
                ];
              };
              genLocations =
                location: originConfig:
                let
                  originNamedLocation = "@ppc_origin${location |> lib.removeSuffix "/" |> lib.replaceString "/" "_"}";
                  jsSource = pkgs.replaceVars "${jsSource'}/nginx/pay-per-crawl.js" {
                    inherit originNamedLocation;
                  };
                in
                {
                  ${originNamedLocation} = originConfig;
                  ${location}.extraConfig = ''
                    # https://github.com/forgemeshlabs/pay-per-crawl-js/blob/c7943df2ed6637499adc05546723725d2d36d04d/nginx/nginx.conf.example
                    js_import ppc from ${jsSource};
                    js_content ppc.gate;

                    include ${config.age.secrets."x402.nginx".path};
                    js_var $ppc_mode gate;
                    js_var $ppc_class_policy "";
                    js_var $ppc_bot_overrides "";
                    js_var $ppc_allow_paths "";
                    js_var $ppc_gate_assets off;
                    # js_var $ppc_trust_header "";
                    js_var $ppc_verify_rdns off; # set $ppc_trust_header with https://nginx.org/r/set_real_ip_from

                    # define all vars used in njs to to prevent https://github.com/forgemeshlabs/pay-per-crawl-js/blob/20cf95dc6a1b620d9da1160bea4b568ca9f82f75/nginx/pay-per-crawl.js#L571 throws https://github.com/nginx/njs/blob/6898f7c9f844ca30af2aed9e8b1fe10f393644a5/nginx/ngx_http_js_module.c#L8266
                    js_var $ppc_status;
                    js_var $ppc_class;
                    js_var $ppc_bot;
                    js_var $ppc_tx;
                    js_var $ppc_reason;
                    js_var $ppc_receipt;
                    js_var $ppc_mpp_receipt;
                    js_var $ppc_cache_control;
                    js_var $ppc_link;
                    js_var $ppc_paid;
                  '';
                };
              genLocationForProxyPassByUrl =
                path':
                let
                  path = "${path'}/";
                in
                genLocations path {
                  proxyPass = config.services.nginx.virtualHosts."n0099.com".locations.${path}.proxyPass;
                };
            in
            lib.mkMerge [
              (genLocationForProxyPassByUrl "/tbm")
              (genLocationForProxyPassByUrl "/tbm/be")
              (genLocationForProxyPassByUrl "/tbm/v1")
            ];
        };
      }
      {
        services.nginx =
          let
            var = "$requesting_from_container";
          in
          {
            appendHttpConfig = ''
              geo ${var} {
                  172.16.0.0/12 1;
              }
            '';
            virtualHosts."n0099.com".locations."/tbm/be/".extraConfig = ''
              if (${var}) {
                  proxy_pass ${config.services.nginx.virtualHosts."n0099.com".locations."/tbm/be/".proxyPass};
              }
            '';
          };
      }
    ];
}
