# Shared context for tests that stub HTTP responses with valid signatures. It
# signs with the test key of the suite (see spec/support/update_check.rb), also
# inside 'with remote update check'.
RSpec.shared_context 'with signature verification' do
  let(:test_private_key) { UpdateCheckAnswers::TEST_KEY }

  before do
    stub_const(
      'UpdateCheck::SignatureVerifier::PUBLIC_KEY_PEM',
      test_private_key.public_to_pem,
    )
  end

  # Build a signed JSON string suitable for stub_request body.
  def signed_json(data)
    sign_data(data).to_json
  end

  # Return a hash with signature added (for direct cache seeding).
  def sign_data(data)
    sign_update_answer(data)
  end

  def binding_fields
    { setup_id: Setting.setup_id.to_s, expires_at: 12.hours.from_now.iso8601 }
  end
end
