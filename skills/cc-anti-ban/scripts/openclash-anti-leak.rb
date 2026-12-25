#!/usr/bin/env ruby
# frozen_string_literal: true

# Generic OpenClash anti-leak & anti-reconnect overwrite script (subscription-agnostic).
# Hardens both minimalist third-party residential subscriptions and full-featured templates:
#   - Uses 2 persistent proxy DoH servers (strips duplicate :853 DoT that triggers context-canceled storms)
#   - Forces sniffer destination override so GFW-poisoned / stale client IPs self-heal via TLS SNI / HTTP Host
#   - Persists Fake-IP mappings and blocks unmapped Fake-IP leakage before GEOIP,private,DIRECT
#   - Converts Auto groups to Fail-Closed fallback (encrypted TCP before QUIC, excluding plaintext socks5)
#   - Blocks WebRTC/STUN, pins AI/ChatGPT/Claude rules, and isolates BT/public trackers from residential egress
#
# Optional env vars:
#   ANTI_LEAK_DIRECT_SRC_CIDRS="192.0.2.50/32"  Comma-separated LAN host IPs/CIDRs (e.g. NAS) routed DIRECT.

require "yaml"

RESERVED_TARGETS = %w[DIRECT REJECT REJECT-DROP PASS].freeze
DOMESTIC_DOH = [
  "https://doh.pub/dns-query#DIRECT",
  "https://dns.alidns.com/dns-query#DIRECT"
].freeze
PRIVATE_DNS = [
  "223.5.5.5#DIRECT",
  "119.29.29.29#DIRECT"
].freeze
ESSENTIAL_FAKEIP_FILTER = [
  "*.lan",
  "*.local",
  "*.arpa",
  "+.local",
  "+.localhost",
  "localhost.ptlogin2.qq.com",
  "+.msftconnecttest.com",
  "+.msftncsi.com",
  "+.cn",
  "geosite:cn",
  "geosite:private",
  "geosite:category-public-tracker",
  "+.services.googleapis.cn",
  "+.googleapis.cn",
  "+.xn--ngstr-lra8j.com"
].freeze
FAKEIP_REJECT_RULE = "IP-CIDR,198.18.0.0/15,REJECT,no-resolve"
STUN_RULES = [
  "DOMAIN-KEYWORD,stun,REJECT",
  "AND,((NETWORK,UDP),(DST-PORT,3478)),REJECT",
  "AND,((NETWORK,UDP),(DST-PORT,3479)),REJECT",
  "AND,((NETWORK,UDP),(DST-PORT,5349)),REJECT",
  "AND,((NETWORK,UDP),(DST-PORT,19302)),REJECT",
  "AND,((NETWORK,TCP),(DST-PORT,3478)),REJECT",
  "AND,((NETWORK,TCP),(DST-PORT,5349)),REJECT"
].freeze
BT_GENERIC_RULES = [
  "GEOSITE,category-public-tracker,DIRECT",
  'DOMAIN-REGEX,(?i)(^|\.)tracker[a-z0-9-]*\.,DIRECT',
  "DOMAIN-KEYWORD,bittorrent,DIRECT",
  "DOMAIN-KEYWORD,torrent,DIRECT"
].freeze
AI_SUFFIXES = %w[
  chatgpt.com
  openai.com
  oaistatic.com
  oaiusercontent.com
  anthropic.com
  claude.ai
  claude.com
  claude.app
  clau.de
  claudemcpclient.com
  claudemcpcontent.com
  claudeusercontent.com
  withpersona.com
  frompersona.com
  sentry.io
  statsigapi.net
  intercom.io
  intercomcdn.com
].freeze
AI_EXACT = %w[
  servd-anthropic-website.b-cdn.net
  anthropic.com.cdn.cloudflare.net
  anthropic.auth0.com
  anthropic-com.ghost.io
  maps.googleapis.com
  browser-intake-us5-datadoghq.com
  cdn.usefathom.com
].freeze
AI_KEYWORDS = %w[datadog sentry sift].freeze
AI_CIDRS_V4 = %w[
  160.79.104.0/23
  153.61.224.0/22
  160.79.104.0/21
].freeze
UDP_QUIC_PROXY_TYPES = %w[hysteria2 hysteria tuic].freeze

def log_message(message, level: "Info")
  puts "#{Time.now.strftime("%Y-%m-%d %H:%M:%S")} [#{level}] #{message}"
end

def direct_src_cidr_rules
  raw = ENV["ANTI_LEAK_DIRECT_SRC_CIDRS"].to_s.strip
  return [] if raw.empty?

  raw.split(",").each_with_object([]) do |item, list|
    token = item.strip
    next if token.empty?

    token = "#{token}/32" unless token.include?("/")
    list << "SRC-IP-CIDR,#{token},DIRECT" if token.match?(%r{\A\d+(?:\.\d+){3}/\d{1,2}\z})
  end
end

def build_ai_pinned_rules(proxy_group)
  rules = []
  AI_SUFFIXES.each { |d| rules << "DOMAIN-SUFFIX,#{d},#{proxy_group}" }
  AI_EXACT.each { |d| rules << "DOMAIN,#{d},#{proxy_group}" }
  AI_KEYWORDS.each { |k| rules << "DOMAIN-KEYWORD,#{k},#{proxy_group}" }
  AI_CIDRS_V4.each { |c| rules << "IP-CIDR,#{c},#{proxy_group},no-resolve" }
  rules << "IP-CIDR6,2607:6bc0::/32,#{proxy_group},no-resolve"
  rules << "IP-ASN,399358,#{proxy_group},no-resolve"
  rules
end

def detect_proxy_group(config)
  groups = Array(config["proxy-groups"]).select { |g| g.is_a?(Hash) && g["name"] }
  return nil if groups.empty?

  group_map = groups.each_with_object({}) { |g, h| h[g["name"].to_s] = g }
  match_target = nil
  Array(config["rules"]).reverse_each do |rule|
    parts = rule.to_s.split(",")
    next unless parts[0] == "MATCH" && parts[1]

    candidate = parts[1].strip
    next if RESERVED_TARGETS.include?(candidate) || !group_map.key?(candidate)

    match_target = candidate
    break
  end

  if match_target
    members = Array(group_map[match_target]["proxies"]).map(&:to_s)
    if members.include?("DIRECT") || members.include?("🎯 全球直连")
      nested = members.find do |m|
        group_map.key?(m) && !%w[DIRECT REJECT 🎯\ 全球直连].include?(m)
      end
      return nested || match_target
    end
    return match_target
  end

  groups.first["name"].to_s
end

def extract_proxy_domains(config)
  Array(config["proxies"]).each_with_object([]) do |proxy, list|
    next unless proxy.is_a?(Hash)

    server = proxy["server"].to_s.strip
    next if server.empty? || server == "localhost"
    next if server.match?(/\A\d+(?:\.\d+){3}\z/) || server.include?(":")

    list << server unless list.include?(server)
  end
end

def dns_already_hardened?(dns)
  return false unless dns.is_a?(Hash)

  nameservers = Array(dns["nameserver"]).map(&:to_s)
  return false if nameservers.empty?
  return false unless nameservers.all? { |s| s.include?("#") && !s.end_with?("#DIRECT") }

  fallbacks = Array(dns["fallback"]).map(&:to_s)
  return false unless fallbacks.all? { |s| s.include?("#") && !s.end_with?("#DIRECT") }

  policy = dns["nameserver-policy"]
  policy.is_a?(Hash) && (policy.key?("geosite:cn") || policy.key?("+.cn"))
end

def leak_filter_entry?(entry)
  s = entry.to_s.downcase
  return true if s.include?("stun")

  # Strip overseas NTP/time servers from fake-ip-filter so they route through proxy,
  # while keeping domestic .cn time servers (e.g., time.*.edu.cn, ntp.*.com.cn).
  s.match?(/\A(?:\+\.)?(?:time|ntp)\./) && !s.end_with?(".cn")
end

def strip_redundant_dot(entries)
  list = Array(entries).map(&:to_s)
  doh_hosts = list.each_with_object({}) do |entry, map|
    if (m = entry.match(%r{\Ahttps://(1\.1\.1\.1|8\.8\.8\.8)/dns-query(#.*)?\z}))
      map[[m[1], m[2].to_s]] = true
    end
  end
  filtered = list.reject do |entry|
    if (m = entry.match(%r{\Atls://(1\.1\.1\.1|8\.8\.8\.8)(#.*)?\z}))
      doh_hosts.key?([m[1], m[2].to_s]) || doh_hosts.any? { |(h, _), _| h == m[1] }
    else
      false
    end
  end
  filtered.empty? ? list : filtered
end

def harden_dns(config, proxy_group, proxy_domains)
  dns = (config["dns"] ||= {})
  if dns_already_hardened?(dns)
    dns["ipv6"] = false
    dns["respect-rules"] = true
    dns["nameserver"] = strip_redundant_dot(dns["nameserver"])
    dns["fallback"] = strip_redundant_dot(dns["fallback"]) if dns["fallback"].is_a?(Array)

    policy = (dns["nameserver-policy"] ||= {})
    policy["geosite:category-public-tracker"] ||= DOMESTIC_DOH.dup

    existing_filter = Array(dns["fake-ip-filter"]).reject { |entry| leak_filter_entry?(entry) }
    dns["fake-ip-filter"] = (existing_filter + ["geosite:category-public-tracker"]).uniq
    return :preserved
  end

  dns["enable"] = true
  dns["ipv6"] = false
  dns["enhanced-mode"] = "fake-ip"
  dns["fake-ip-range"] ||= "198.18.0.1/16"
  dns["listen"] ||= "0.0.0.0:7874"
  dns["respect-rules"] = true
  dns["use-hosts"] = true
  dns["default-nameserver"] = ["223.5.5.5", "119.29.29.29"]
  dns["proxy-server-nameserver"] = DOMESTIC_DOH + PRIVATE_DNS
  dns["nameserver"] = [
    "https://1.1.1.1/dns-query##{proxy_group}",
    "https://8.8.8.8/dns-query##{proxy_group}"
  ]
  dns.delete("fallback")
  dns.delete("fallback-filter")

  policy = dns["nameserver-policy"].is_a?(Hash) ? dns["nameserver-policy"].dup : {}
  policy.delete("+.cn")
  policy.delete("geosite:cn")
  policy.delete("geosite:private")
  policy.delete("geosite:category-public-tracker")
  policy["+.cn"] = DOMESTIC_DOH.dup
  policy["geosite:cn"] = DOMESTIC_DOH.dup
  policy["geosite:private"] = PRIVATE_DNS.dup
  policy["geosite:category-public-tracker"] = DOMESTIC_DOH.dup
  proxy_domains.each do |host|
    policy[host] = DOMESTIC_DOH.dup
  end
  dns["nameserver-policy"] = policy

  existing_filter = Array(dns["fake-ip-filter"]).reject { |entry| leak_filter_entry?(entry) }
  dns["fake-ip-filter"] = (existing_filter + ESSENTIAL_FAKEIP_FILTER + proxy_domains).uniq
  :hardened
end

def harden_sniffer(config)
  existing = config["sniffer"].is_a?(Hash) ? config["sniffer"] : {}
  config["sniffer"] = {
    "enable" => true,
    "force-dns-mapping" => true,
    "parse-pure-ip" => true,
    "override-destination" => true,
    "sniff" => {
      "QUIC" => { "ports" => [443] },
      "TLS" => { "ports" => [443, 8443] },
      "HTTP" => { "ports" => [80, "8080-8880"], "override-destination" => true }
    },
    "force-domain" => (Array(existing["force-domain"]) + [
      "+.netflix.com", "+.nflxvideo.net", "+.amazonaws.com", "+.media.dssott.com"
    ]).uniq,
    "skip-domain" => (Array(existing["skip-domain"]) + [
      "Mijia Cloud", "dlg.io.mi.com", "+.oray.com", "+.sunlogin.net", "+.push.apple.com"
    ]).uniq
  }
  :hardened
end

def harden_profile(config)
  config["keep-alive-idle"] = 15
  config["keep-alive-interval"] = 15
  profile = config["profile"].is_a?(Hash) ? config["profile"] : (config["profile"] = {})
  profile["store-selected"] = true
  profile["store-fake-ip"] = true
  :hardened
end

def harden_proxy_groups(config)
  groups = Array(config["proxy-groups"])
  return :skipped if groups.empty?

  proxy_types = Array(config["proxies"]).each_with_object({}) do |proxy, map|
    next unless proxy.is_a?(Hash) && proxy["name"]

    map[proxy["name"].to_s] = proxy["type"].to_s.downcase
  end

  updated = false
  groups.each do |group|
    next unless group.is_a?(Hash)

    name = group["name"].to_s
    gtype = group["type"].to_s.downcase

    if name == "Auto" && %w[url-test fallback].include?(gtype)
      members = Array(group["proxies"]).map(&:to_s).reject { |m| %w[DIRECT COMPATIBLE].include?(m) }
      unless members.empty?
        non_socks = members.reject { |m| proxy_types[m] == "socks5" }
        filtered = non_socks.empty? ? members : non_socks
        sorted = filtered.each_with_index.sort_by do |member, idx|
          [UDP_QUIC_PROXY_TYPES.include?(proxy_types[member]) ? 1 : 0, idx]
        end.map(&:first)
        group["proxies"] = sorted
      end

      group["type"] = "fallback"
      group["interval"] = 60
      group["max-failed-times"] = 5
      group["empty-fallback"] = "REJECT"
      group["url"] = "http://www.gstatic.com/generate_204" if group["url"].to_s.strip.empty?
      group.delete("tolerance")
      updated = true
    elsif name == "Proxy" && gtype == "select"
      members = Array(group["proxies"]).map(&:to_s).reject { |m| %w[DIRECT COMPATIBLE].include?(m) }
      unless members.empty?
        if members.include?("Auto") && members.first != "Auto"
          members.delete("Auto")
          members.unshift("Auto")
        end
        group["proxies"] = members
        updated = true
      end
    end
  end

  updated ? :hardened : :unchanged
end

def rule_key(rule)
  parts = rule.to_s.split(",")
  return nil if parts.length < 2

  "#{parts[0].strip},#{parts[1].strip}"
end

def harden_rules(config, proxy_group)
  bypass_rules = direct_src_cidr_rules + BT_GENERIC_RULES
  ai_rules = build_ai_pinned_rules(proxy_group)
  managed = [FAKEIP_REJECT_RULE, *STUN_RULES, *bypass_rules, *ai_rules]
  rules = Array(config["rules"]).map(&:to_s).reject { |r| managed.include?(r) }
  rules.pop while rules.last == "MATCH,REJECT"

  minimalist = rules.length <= 10 && rules.none? do |r|
    r.start_with?("GEOSITE,cn,", "GEOSITE,geolocation-!cn,")
  end

  if minimalist
    config["rules"] = [
      FAKEIP_REJECT_RULE,
      "GEOSITE,private,DIRECT",
      "GEOIP,LAN,DIRECT,no-resolve",
      "GEOIP,private,DIRECT,no-resolve",
      *STUN_RULES,
      *bypass_rules,
      *ai_rules,
      "GEOSITE,category-ntp,#{proxy_group}",
      "GEOSITE,anthropic,#{proxy_group}",
      "GEOSITE,openai,#{proxy_group}",
      "GEOSITE,category-ai-!cn,#{proxy_group}",
      "GEOSITE,cloudflare,#{proxy_group}",
      "GEOSITE,google,#{proxy_group}",
      "GEOSITE,gfw,#{proxy_group}",
      "GEOSITE,geolocation-!cn,#{proxy_group}",
      "GEOSITE,cn,DIRECT",
      "GEOIP,CN,DIRECT",
      "MATCH,#{proxy_group}",
      "MATCH,REJECT"
    ]
    return :expanded
  end

  existing_keys = rules.each_with_object({}) do |r, set|
    k = rule_key(r)
    set[k] = true if k
  end
  missing_ai = ai_rules.reject { |r| existing_keys.key?(rule_key(r)) }

  leading_private = rules.take_while do |r|
    r.start_with?("GEOSITE,private,", "GEOIP,private,", "GEOIP,LAN,")
  end.length
  rules.insert(leading_private, *STUN_RULES, *bypass_rules, *missing_ai)
  rules.unshift(FAKEIP_REJECT_RULE)

  if rules.last
    parts = rules.last.split(",")
    if parts[0] == "MATCH" && !%w[DIRECT REJECT REJECT-DROP].include?(parts[1].to_s.strip)
      rules << "MATCH,REJECT"
    end
  end

  config["rules"] = rules
  :augmented
end

def write_atomic(path, contents)
  mode = File.exist?(path) ? (File.stat(path).mode & 0o777) : 0o600
  temp = "#{path}.antileak.#{Process.pid}"
  begin
    File.open(temp, File::WRONLY | File::CREAT | File::EXCL, mode) do |file|
      file.write(contents)
      file.flush
      file.fsync
    end
    File.chmod(mode, temp)
    File.rename(temp, path)
  ensure
    File.unlink(temp) if File.exist?(temp)
  end
end

config_path = ARGV[0]
abort "Usage: openclash-anti-leak.rb CONFIG" unless config_path

config = YAML.safe_load(File.read(config_path), aliases: true)
proxy_group = detect_proxy_group(config)
unless proxy_group
  log_message "Anti-leak: no proxy-groups found, skipping."
  exit 0
end

proxy_domains = extract_proxy_domains(config)
dns_mode = harden_dns(config, proxy_group, proxy_domains)
sniffer_mode = harden_sniffer(config)
profile_mode = harden_profile(config)
pg_mode = harden_proxy_groups(config)
rules_mode = harden_rules(config, proxy_group)

write_atomic(config_path, YAML.dump(config))
log_message "Anti-leak applied (group=#{proxy_group}, dns=#{dns_mode}, sniffer=#{sniffer_mode}, profile=#{profile_mode}, proxy_groups=#{pg_mode}, rules=#{rules_mode}, domains=#{proxy_domains.length})."
