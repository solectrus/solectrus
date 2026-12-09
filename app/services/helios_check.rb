require 'net/http'

class HeliosCheck
  include Singleton

  HOSTNAME = 'helios'.freeze
  # Helios listens on 3000 inside its container; the browser reaches it via
  # the host-mapped port 3999 (see the compose.yaml of HELIOS: 3999:3000).
  PROBE_PORT = 3000
  BROWSER_PORT = 3999
  HEALTH_PATH = '/up'.freeze
  VERSION_HEADER = 'X-Version'.freeze
  ACTION_REQUIRED_HEADER = 'X-Action-Required'.freeze
  BROWSER_URL_HEADER = 'X-Browser-Url'.freeze
  CACHE_KEY = 'HeliosCheck:version'.freeze
  CACHE_DURATION = 24.hours
  ABSENT_CACHE_DURATION = 1.hour
  ACTION_REQUIRED_CACHE_KEY = 'HeliosCheck:action_required'.freeze
  ACTION_REQUIRED_CACHE_DURATION = 30.seconds
  NO_ACTION_CACHE_DURATION = 1.hour
  CACHE_RACE_TTL = 30
  PROBE_TIMEOUT = 1
  private_constant :HOSTNAME,
                   :PROBE_PORT,
                   :BROWSER_PORT,
                   :HEALTH_PATH,
                   :VERSION_HEADER,
                   :ACTION_REQUIRED_HEADER,
                   :BROWSER_URL_HEADER,
                   :CACHE_KEY,
                   :CACHE_DURATION,
                   :ABSENT_CACHE_DURATION,
                   :ACTION_REQUIRED_CACHE_KEY,
                   :ACTION_REQUIRED_CACHE_DURATION,
                   :NO_ACTION_CACHE_DURATION,
                   :CACHE_RACE_TTL,
                   :PROBE_TIMEOUT

  class << self
    delegate :available?,
             :version,
             :action_required?,
             :browser_url,
             :clear_cache!,
             to: :instance
  end

  # In development and test no Helios runs beside the application to probe, in
  # production one can (see UpdateCheck.skip_http?).
  def self.skip_http?
    Rails.env.local?
  end

  def available?
    version.present?
  end

  # `cached: false` asks HELIOS instead of the cache and renews the cache with
  # the answer. For a caller that needs the version that runs now: the cache
  # can hold the version from before an update of HELIOS. Such a caller runs
  # rarely: the report to the update server (see UserAgentBuilder), and once a
  # minute at most within a page while the hint on outdated images names
  # HELIOS (see UpdateCheck#running_versions).
  #
  # Without an answer it returns nil and leaves the cache alone. Watchtower
  # restarts HELIOS on each of its releases, and a probe in that moment must
  # not hide HELIOS for a day. For the same reason, the cache holds "no
  # HELIOS" for an hour only, like after an empty cache during such a restart.
  def version(cached: true)
    return if self.class.skip_http?
    return renew_version unless cached

    Rails
      .cache
      .fetch(CACHE_KEY, race_condition_ttl: CACHE_RACE_TTL) do |_key, options|
        found = probe(VERSION_HEADER).presence
        options.expires_in = found ? CACHE_DURATION : ABSENT_CACHE_DURATION
        found || false
      end
      .presence
  end

  # HELIOS asks the user to come over: its configuration is incomplete, or its
  # stack waits for a restart or fails. The two answers keep for different
  # times. A new request of HELIOS can reach the user an hour late. A request
  # the user has done in HELIOS must leave the page soon, or it confuses them.
  def action_required?
    return false unless available?

    Rails.cache.fetch(
      ACTION_REQUIRED_CACHE_KEY,
      race_condition_ttl: CACHE_RACE_TTL,
    ) do |_key, options|
      required = probe(ACTION_REQUIRED_HEADER) == '1'
      options.expires_in =
        required ? ACTION_REQUIRED_CACHE_DURATION : NO_ACTION_CACHE_DURATION
      required
    end
  end

  # Where the menu item of HELIOS leads (see HeliosController): the URL HELIOS
  # was opened at last, as HELIOS reports it. The host of the request is not
  # enough: behind a reverse proxy it names the domain, where the port of
  # HELIOS is often closed. An older HELIOS reports none, and the link then
  # takes the host of the request.
  def browser_url(request)
    reported = probe(BROWSER_URL_HEADER) unless self.class.skip_http?

    # The browser goes to the URL as it is, so it must be a web address
    if reported&.match?(%r{\Ahttps?://})
      reported
    else
      "#{request.protocol}#{request.host}:#{BROWSER_PORT}"
    end
  end

  def clear_cache!
    Rails.cache.delete(CACHE_KEY)
    Rails.cache.delete(ACTION_REQUIRED_CACHE_KEY)
  end

  private

  def renew_version
    probe(VERSION_HEADER).presence&.tap { Rails.cache.write(CACHE_KEY, it, expires_in: CACHE_DURATION) }
  end

  def probe(header)
    response =
      Net::HTTP.start(
        HOSTNAME,
        PROBE_PORT,
        open_timeout: PROBE_TIMEOUT,
        read_timeout: PROBE_TIMEOUT,
      ) { |http| http.get(HEALTH_PATH) }

    response[header] if response.is_a?(Net::HTTPSuccess)
  rescue StandardError => e
    Rails.logger.debug { "HeliosCheck: not available: #{e.class}: #{e.message}" }
    nil
  end
end
