module UpdateCheck::SignatureCache
  # How long a cached answer is served after the moment it names, because the
  # update server can be unreachable. The same window as the stale phase.
  GRACE = UpdateCheck::Refresh::STALE_GRACE_PERIOD
  private_constant :GRACE

  private

  # Whether a cached answer may be used, and its content if it may.
  #
  # Two questions are asked of it. Whether the update server wrote it, which
  # the signature answers, and whether it was written for this installation
  # and still counts, which the answer itself carries (see
  # UpdateCheck::BindingVerifier).
  #
  # Keep an immutable copy of the complete signed answer. Only equal content
  # reuses the signature check. The moment is asked on every read.
  def resolve_cached(cached_data)
    if @verified_result && @verified_result == cached_data.except(:notifications)
      verify_deadline!
    else
      verify_and_memoize(cached_data)
    end

    @verified_result
  rescue UpdateCheck::SignatureVerifier::InvalidSignatureError,
         UpdateCheck::BindingVerifier::InvalidBindingError => e
    discard_cache(e.message)
  end

  def verify_and_memoize(data)
    UpdateCheck::BindingVerifier.new(data).verify!(grace: GRACE)
    UpdateCheck::SignatureVerifier.new(data).verify!

    memoize_verified(data)
  end

  # Retain the signed envelope, so consumers can verify the grant independently
  # of this reader. Notifications are unsigned and are imported separately.
  #
  # UpdateCheck::Refresh#store_success calls this for an answer that arrived
  # over the wire, where UpdateCheck::HttpClient has verified both already.
  def memoize_verified(data)
    @verified_until = UpdateCheck::BindingVerifier.new(data).valid_until(grace: GRACE)
    @verified_result = UpdateCheck::Grant.immutable(data.except(:notifications))
  end

  def verify_deadline!
    return if @verified_until.future?

    raise UpdateCheck::BindingVerifier::InvalidBindingError, 'Expired answer'
  end

  def reset_verified_cache!
    @verified_result = nil
    @verified_until = nil
  end

  # An answer that cannot be used is not worth keeping either. Dropping it
  # makes the next call ask the update server again, which is what an
  # installation that expired its answer needs. The sensor list goes with it,
  # so nothing that the answer had opened outlives it.
  #
  # The retry throttle stays. A failed request sets it, and it keeps the next
  # requests away from a server that just did not answer. Clearing it here
  # would run one more request into the same timeout.
  def discard_cache(reason)
    Rails.logger.error("UpdateCheck: #{reason} in cache, clearing")
    drop_answer!

    UpdateCheck::Refresh::UNKNOWN
  end
end
