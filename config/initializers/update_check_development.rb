# Not part of the Docker image: .dockerignore excludes this file.
#
# Development asks a local update server, which runs only on demand (see
# UpdateCheck::HttpClient#update_url). While it is down, no answer arrives and
# the sponsor features stay locked.
#
# UPDATE_CHECK_ANSWER in .env.development.local can hold an answer that the
# local update server signed for this installation in advance (its task
# dev:offline_answer prints one).
#
# It goes into the cache as a stale answer. So UpdateCheck still asks the update
# server first, and it verifies the answer like any other one. A real answer
# replaces it.
return unless Rails.env.development?

# The answer goes in whenever the cache is empty, not only at boot: the cache
# can lose it while the app runs, as Summary.reset! clears the whole cache.
module UpdateCheckOfflineAnswer
  def get
    super || seed_offline_answer
  end

  private

  def seed_offline_answer
    json = ENV.fetch('UPDATE_CHECK_ANSWER', nil).presence
    return unless json

    answer = JSON.parse(json, symbolize_names: true)
    binding = UpdateCheck::BindingVerifier.new(answer)
    return unless binding.expires_at&.future?

    set(
      answer,
      fresh_until: Time.current,
      usable_until: binding.valid_until(grace: UpdateCheck::Refresh::STALE_GRACE_PERIOD),
    )
    local_cache
  end
end

# UpdateCheck lives in app/ and is reloaded, so each reload prepends again.
Rails.application.config.to_prepare do
  UpdateCheck::CacheManager.prepend(UpdateCheckOfflineAnswer)
end
