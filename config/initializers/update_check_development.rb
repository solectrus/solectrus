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

# UpdateCheck lives in app/ and is reloaded, so this runs on every reload. The
# cache outlives a reload, so only an empty cache gets the answer.
Rails.application.config.to_prepare do
  json = ENV.fetch('UPDATE_CHECK_ANSWER', nil).presence
  next unless json

  cache = UpdateCheck.instance.cache_manager
  next if cache.get

  answer = JSON.parse(json, symbolize_names: true)
  binding = UpdateCheck::BindingVerifier.new(answer)
  next unless binding.expires_at&.future?

  cache.set(
    answer,
    fresh_until: Time.current,
    usable_until: binding.valid_until(grace: UpdateCheck::Refresh::STALE_GRACE_PERIOD),
  )
end
