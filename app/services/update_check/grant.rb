require_relative '../../../config/image_integrity'

# A feature grant is read from the signed answer, never from a boolean or from
# premium fields copied out of it. Every consumer verifies the answer here, on
# each read.
class UpdateCheck::Grant
  include Singleton

  def initialize
    @mutex = Mutex.new
  end

  def self.read(answer)
    instance.read(answer)
  end

  # A grant counts while the answer names a reason, until its end. The update
  # server drops the reason when a grant ends, but its last answer is served
  # for another day when the server cannot be reached
  # (see Refresh::STALE_GRACE_PERIOD).
  def self.active?(answer = read(UpdateCheck.instance.latest))
    return false if answer[:premium_reason].blank?

    ends_at = ends_at(answer)
    ends_at.nil? || ends_at.future?
  end

  # Only a grant that ends carries an end.
  def self.ends_at(answer)
    Time.zone.parse(answer[:premium_ends_at].to_s) if answer[:premium_reason].present?
  end

  # Copy before freezing: neither a caller nor the cache may retain a mutable
  # string or collection inside an answer that has already been verified.
  def self.immutable(value)
    case value
    when Hash
      value.to_h { |key, entry| [immutable(key), immutable(entry)] }.freeze
    when Array
      value.map { immutable(it) }.freeze
    when String
      value.dup.freeze
    else
      value
    end
  end

  def read(answer)
    return UpdateCheck::Refresh::UNKNOWN unless answer.is_a?(Hash)

    candidate = answer.except(:notifications)
    @mutex.synchronize do
      return UpdateCheck::Refresh::UNKNOWN unless image_intact?

      unless @answer == candidate
        snapshot = self.class.immutable(candidate)
        UpdateCheck::SignatureVerifier.new(snapshot).verify!
        binding = UpdateCheck::BindingVerifier.new(snapshot)
        binding.verify!(grace: UpdateCheck::Refresh::STALE_GRACE_PERIOD)
        @valid_until = binding.valid_until(grace: UpdateCheck::Refresh::STALE_GRACE_PERIOD)
        @answer = snapshot
      end

      # Content equality with the immutable snapshot permits memoizing the
      # signature. The clock and the installation id can still change.
      return UpdateCheck::Refresh::UNKNOWN unless @valid_until.future? && @answer[:setup_id].to_s == Setting.setup_id.to_s

      @answer
    end
  rescue UpdateCheck::SignatureVerifier::InvalidSignatureError,
         UpdateCheck::BindingVerifier::InvalidBindingError
    UpdateCheck::Refresh::UNKNOWN
  end

  private

  # config/boot.rb checks the files of the Docker image before Rails loads. A
  # grant checks them again, once per process: it counts only in the files the
  # build signed.
  def image_intact?
    return @image_intact unless @image_intact.nil?

    @image_intact = !docker_image? || signed_files?
  end

  def signed_files?
    ImageIntegrity.new(Rails.root).verify!
    true
  rescue ImageIntegrity::Invalid => e
    Rails.logger.error("Sponsor features stay locked: #{e.message}")
    false
  end

  def docker_image?
    DockerImage::BUILT
  end
end
