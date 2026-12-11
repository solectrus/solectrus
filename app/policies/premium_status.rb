# Whether this installation has the full feature set, and why.
#
# The update server decides both. This class only reads its answer, so the
# phases stay in one place instead of being re-derived from single flags here.
#
# A grant this app cannot name still opens the features. The update server can
# add one at any time, and it reaches this app before the release that knows
# the name. Filtering here would lock the features of an installation the
# server just granted them to. Only the rendering needs the name, and it falls
# back to a text that gives none (see PremiumStatus::Component).
#
# There is no fallback to the older single flags. After an update, the next
# check asks the server again. The previous answer serves only while the server
# does not answer (see UpdateCheck::Refresh#fresh?).
class PremiumStatus
  # Only these two grants end. A subscription runs until it is cancelled, a
  # manual grant has no end at all. The list serves the simulation, which must
  # fabricate an end for them - the real answer carries one.
  TIMED_REASONS = %i[intro free_trial].freeze
  public_constant :TIMED_REASONS

  class << self
    delegate :trial_available?, to: UpdateCheck

    # Whether the update server answered at all. Without an answer there is no
    # reason, and the features are locked - but the installation did nothing to
    # deserve that, so the two cases must not read alike.
    delegate :unknown?, to: UpdateCheck
  end

  def self.reason
    grant[:premium_reason].presence&.to_sym
  end

  def self.active?
    UpdateCheck::Grant.active?
  end

  # The answer carries an end only for a grant that ends, so the answer decides
  # this and not a list of names here. A grant this app cannot name therefore
  # gets its countdown too.
  def self.ends_at
    UpdateCheck::Grant.ends_at(grant)
  end

  def self.grant
    UpdateCheck::Grant.read(UpdateCheck.instance.latest)
  end
  private_class_method :grant
end
