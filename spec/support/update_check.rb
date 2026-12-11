# The test suite asks no update server. It signs the answers with a key of its
# own, which lives only in this process, and puts it in place of the public key
# of the update server.
module UpdateCheckAnswers
  TEST_KEY = OpenSSL::PKey.generate_key('ED25519')
  SERVER_PUBLIC_KEY = UpdateCheck::SignatureVerifier.const_get(:PUBLIC_KEY_PEM)
  public_constant :TEST_KEY, :SERVER_PUBLIC_KEY

  # The answer every example starts with: registered, with every feature.
  def default_update_answer
    {
      version: Rails.configuration.x.git.commit_version,
      registration_status: 'complete',
      premium_reason: 'development',
    }
  end

  # Fresh for the whole run, so no example asks the update server unless it
  # clears the cache itself.
  def seed_update_answer
    UpdateCheck.instance.cache_manager.set(
      sign_update_answer(default_update_answer, expires_at: 10.years.from_now.iso8601),
      fresh_until: 10.years.from_now,
      usable_until: 10.years.from_now,
    )
  end

  # Every answer of the update server is bound to one installation and to one
  # moment, and both are signed with it (see UpdateCheck::BindingVerifier). An
  # example that does not care about the binding gets a valid one.
  def sign_update_answer(data, key: TEST_KEY, **binding)
    bound = { setup_id: Setting.setup_id.to_s, expires_at: 12.hours.from_now.iso8601 }.merge(binding, data)
    canonical = UpdateCheck::SignatureVerifier.canonical_json(bound.except(:signature, :notifications))
    bound.merge(signature: Base64.strict_encode64(key.sign(nil, canonical)))
  end
end

RSpec.configure do |config|
  config.include UpdateCheckAnswers

  # Before every other hook, because some of them read the grant (see
  # spec/support/sensor_setup.rb). The cache is seeded again for each example,
  # because UpdateCheck is a singleton and an earlier example can change or
  # clear it.
  config.prepend_before do
    stub_const('UpdateCheck::SignatureVerifier::PUBLIC_KEY_PEM', UpdateCheckAnswers::TEST_KEY.public_to_pem)
    # The grant memoizes its last verified answer, which an example must not
    # inherit.
    Singleton.__init__(UpdateCheck::Grant)
    seed_update_answer
  end
end

# The recorded answer of the update server, played back over HTTP. It carries
# the signature of the update server, so its public key applies.
RSpec.shared_context 'with remote update check' do
  before do
    stub_const('UpdateCheck::SignatureVerifier::PUBLIC_KEY_PEM', UpdateCheckAnswers::SERVER_PUBLIC_KEY)
    UpdateCheck.instance.clear_cache!
  end
end
