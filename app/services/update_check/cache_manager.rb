class UpdateCheck::CacheManager
  LOCAL_CACHE_DURATION = 5.minutes
  private_constant :LOCAL_CACHE_DURATION

  def initialize
    @local_cache = Concurrent::Map.new
    @mutex = Mutex.new
  end

  # Returns the wrapped entry { data:, fresh_until:, usable_until: } or nil.
  def get
    local_cache || @mutex.synchronize { rails_cache }
  end

  # The entry names the app version that stored it, so the next version can
  # tell the answer is not its own (see UpdateCheck::Refresh#fresh?).
  def set(data, fresh_until:, usable_until:)
    entry = { data:, fresh_until:, usable_until:, version: Rails.configuration.x.git.commit_version }
    @mutex.synchronize do
      memoize_local(entry)
      Rails.cache.write(cache_key, entry, expires_in: (usable_until - Time.current).seconds)
    end
  end

  # The answer stays usable, but no longer counts as fresh: the next call asks
  # the update server again (see UpdateCheck#running_versions).
  #
  # Read and write under one lock, so an answer that another thread stores
  # meanwhile is not replaced by the older one read here.
  def expire
    @mutex.synchronize do
      # The shared store first: another process may have stored a newer answer
      entry = rails_cache || local_cache
      next unless entry.is_a?(Hash) && entry[:usable_until].acts_like?(:time) && entry[:usable_until].future?

      expired = entry.merge(fresh_until: Time.current)
      memoize_local(expired)
      Rails.cache.write(cache_key, expired, expires_in: (entry[:usable_until] - Time.current).seconds)
    end
  end

  def delete
    @mutex.synchronize do
      Rails.cache.delete(cache_key)
      @local_cache.delete(cache_key)
    end
  end

  # Retry throttle: blocks new fetch attempts for a short period
  # after a failure during the stale phase.
  def throttle_retry!(duration)
    Rails.cache.write(retry_throttle_key, true, expires_in: duration)
  end

  def retry_throttled?
    Rails.cache.read(retry_throttle_key) || false
  end

  def clear_retry_throttle
    Rails.cache.delete(retry_throttle_key)
  end

  # Skip cache methods - simple boolean status with automatic expiration
  def skipped_prompt?
    Rails.cache.read(skip_cache_key) || false
  end

  def skip_prompt!(skip_prompt_duration)
    Rails.cache.write(skip_cache_key, true, expires_in: skip_prompt_duration)
  end

  # The banner has a switch of its own. It asks for the registration, which is
  # the deadline that stops the installation, so it must not be silenced by an
  # answer given to the sponsoring question.
  def snoozed_banner?
    Rails.cache.read(banner_snooze_key) || false
  end

  def snooze_banner!(duration)
    Rails.cache.write(banner_snooze_key, true, expires_in: duration)
  end

  # The hint on the outdated database images has a switch of its own, so a
  # "remind me later" given to it silences nothing else.
  def snoozed_outdated_stack?
    Rails.cache.read(outdated_stack_snooze_key) || false
  end

  def snooze_outdated_stack!(duration)
    Rails.cache.write(outdated_stack_snooze_key, true, expires_in: duration)
  end

  def cached_local?
    local_cache.present?
  end

  def cached_rails?
    Rails.cache.exist?(cache_key)
  end

  def cached?
    cached_local? || cached_rails?
  end

  # No version in the key: after an update, the answer of the previous version
  # bridges a short outage of the update server.
  def cache_key
    'UpdateCheck:Answer'
  end

  # No version in the key: an update must not bring back a page the admin has
  # just dismissed. The answer itself decides again after the skip expires.
  def skip_cache_key
    'UpdateCheck:Skip'
  end

  def banner_snooze_key
    "UpdateCheck:BannerSnooze:#{Rails.configuration.x.git.commit_version}"
  end

  # No version in the key: an update of this app changes no database image, so
  # it must not bring back the hint before the snooze ends.
  def outdated_stack_snooze_key
    'UpdateCheck:OutdatedStackSnooze'
  end

  def retry_throttle_key
    "UpdateCheck:RetryThrottle:#{Rails.configuration.x.git.commit_version}"
  end

  private

  def local_cache
    cache = @local_cache[cache_key]
    cache[:entry] if cache && Time.current < cache[:expires_at]
  end

  def memoize_local(entry)
    @local_cache[cache_key] = { entry:, expires_at: Time.current + LOCAL_CACHE_DURATION }
  end

  def rails_cache
    entry = Rails.cache.read(cache_key)
    memoize_local(entry) if entry
    entry
  end
end
