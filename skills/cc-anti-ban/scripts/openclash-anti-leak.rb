#!/usr/bin/env ruby
# frozen_string_literal: true

# OpenClash custom overwrite script: prevents DNS leaks, UDP fallthrough-to-DIRECT
# leaks on udp:false nodes, overseas CDN leaks, and WebRTC/STUN leaks for both
# minimalist third-party residential subscriptions and full-featured templates.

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
  "+.services.googleapis.cn",
  "+.googleapis.cn",
  "+.xn--ngstr-lra8j.com"
].freeze
STUN_RULES = [
  "DOMAIN-KEYWORD,stun,REJECT",
  "AND,((NETWORK,UDP),(DST-PORT,3478)),REJECT",
  "AND,((NETWORK,UDP),(DST-PORT,3479)),REJECT",
  "AND,((NETWORK,UDP),(DST-PORT,5349)),REJECT",
  "AND,((NETWORK,UDP),(DST-PORT,19302)),REJECT",
  "AND,((NETWORK,TCP),(DST-PORT,3478)),REJECT",
  "AND,((NETWORK,TCP),(DST-PORT,5349)),REJECT"
].freeze

CLAUDE_SUFFIXES = %w[
  anthropic.com
  claude.ai
  claude.com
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
CLAUDE_EXACT = %w[
  servd-anthropic-website.b-cdn.net
  anthropic.com.cdn.cloudflare.net
  anthropic.auth0.com
  anthropic-com.ghost.io
  maps.googleapis.com
  browser-intake-us5-datadoghq.com
  cdn.usefathom.com
].freeze
CLAUDE_KEYWORDS = %w[datadog sentry sift].freeze

def log_message(message, level: "Info")
  puts "#{Time.now.strftime("%Y-%m-%d %H:%M:%S")} [#{level}] #{message}"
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

def clean_fakeip_filter(dns)
  return unless dns.is_a?(Hash) && dns["fake-ip-filter"].is_a?(Array)

  dns["fake-ip-filter"] = dns["fake-ip-filter"].reject { |entry| leak_filter_entry?(entry) }
end

def harden_dns(config, proxy_group, proxy_domains)
  dns = (config["dns"] ||= {})
  if dns_already_hardened?(dns)
    clean_fakeip_filter(dns)
    dns["ipv6"] = false
    dns["respect-rules"] = true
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
    "https://8.8.8.8/dns-query##{proxy_group}",
    "tls://1.1.1.1##{proxy_group}",
    "tls://8.8.8.8##{proxy_group}"
  ]
  dns.delete("fallback")
  dns.delete("fallback-filter")

  policy = dns["nameserver-policy"].is_a?(Hash) ? dns["nameserver-policy"].dup : {}
  policy.delete("+.cn")
  policy.delete("geosite:cn")
  policy.delete("geosite:private")
  policy["+.cn"] = DOMESTIC_DOH.dup
  policy["geosite:cn"] = DOMESTIC_DOH.dup
  policy["geosite:private"] = PRIVATE_DNS.dup
  proxy_domains.each do |host|
    policy[host] = DOMESTIC_DOH.dup
  end
  dns["nameserver-policy"] = policy

  existing_filter = Array(dns["fake-ip-filter"]).reject { |entry| leak_filter_entry?(entry) }
  dns["fake-ip-filter"] = (existing_filter + ESSENTIAL_FAKEIP_FILTER + proxy_domains).uniq
  :hardened
end

def build_minimalist_rules(proxy_group)
  claude_rules = []
  CLAUDE_SUFFIXES.each { |d| claude_rules << "DOMAIN-SUFFIX,#{d},#{proxy_group}" }
  CLAUDE_EXACT.each { |d| claude_rules << "DOMAIN,#{d},#{proxy_group}" }
  CLAUDE_KEYWORDS.each { |k| claude_rules << "DOMAIN-KEYWORD,#{k},#{proxy_group}" }

  [
    "GEOSITE,private,DIRECT",
    "GEOIP,LAN,DIRECT,no-resolve",
    "GEOIP,private,DIRECT,no-resolve",
    *STUN_RULES,
    *claude_rules,
    "GEOSITE,category-ntp,#{proxy_group}",
    "GEOSITE,anthropic,#{proxy_group}",
    "GEOSITE,openai,#{proxy_group}",
    "GEOSITE,category-ai-!cn,#{proxy_group}",
    "GEOSITE,cloudflare,#{proxy_group}",
    "GEOSITE,google,#{proxy_group}",
    "GEOSITE,gfw,#{proxy_group}",
    "GEOSITE,geolocation-!cn,#{proxy_group}",
    "IP-CIDR,160.79.104.0/21,#{proxy_group},no-resolve",
    "IP-CIDR6,2607:6bc0::/32,#{proxy_group},no-resolve",
    "IP-ASN,399358,#{proxy_group},no-resolve",
    "GEOSITE,cn,DIRECT",
    "GEOIP,CN,DIRECT",
    "MATCH,#{proxy_group}",
    "MATCH,REJECT"
  ]
end

def harden_rules(config, proxy_group)
  rules = Array(config["rules"]).map(&:to_s).reject { |r| STUN_RULES.include?(r) }
  rules.pop while rules.last == "MATCH,REJECT"

  minimalist = rules.length <= 10 && rules.none? do |r|
    r.start_with?("GEOSITE,cn,", "GEOSITE,geolocation-!cn,")
  end

  if minimalist
    config["rules"] = build_minimalist_rules(proxy_group)
    return :expanded
  end

  leading_private = rules.take_while do |r|
    r.start_with?("GEOSITE,private,", "GEOIP,private,", "GEOIP,LAN,")
  end.length
  rules.insert(leading_private, *STUN_RULES)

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
rules_mode = harden_rules(config, proxy_group)

write_atomic(config_path, YAML.dump(config))
log_message "Anti-leak applied (group=#{proxy_group}, dns=#{dns_mode}, rules=#{rules_mode}, domains=#{proxy_domains.length})."
