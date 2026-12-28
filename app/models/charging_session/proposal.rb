# The proposals of offsite sessions (see ChargingSession::OffsiteDetection).
# A proposal is an offsite session without the mark `assigned_manually`: the
# daily build found the charge, and the user did not decide yet. A save
# through the model accepts it, because it sets the mark. A dismissed
# proposal keeps its row with the mark, so the next build does not make it
# again.
#
# An offsite session of a car with the mark blocks a proposal of this car in
# its time (see #blocks?), so the build makes no second session of an
# entered charge.
module ChargingSession::Proposal
  extend ActiveSupport::Concern

  included do
    # The open proposals of the build
    scope :proposals, -> { offsite.where(assigned_manually: false) }

    # The sessions that count: each wallbox session and each offsite
    # session that the user entered or accepted, but no proposal and no
    # dismissed one
    scope :effective,
          lambda {
            where(dismissed: false).where(arel_table[:kind].eq('wallbox').or(arel_table[:assigned_manually].eq(true)))
          }

    # The sessions whose time reaches into the given times. A session
    # without an end lasts a moment.
    scope :overlapping, ->(from, to) { where(started_at: ...to).where('COALESCE(ended_at, started_at) > ?', from) }

    # A new or changed offsite session replaces the proposals of its time
    after_save :remove_blocked_proposals, if: -> { offsite? && !dismissed? }
  end

  class_methods do
    # The energy of a rise of the state of charge in the battery, in kWh, or
    # nil without the capacity. A receipt shows more, because the charge
    # loses energy.
    def estimate(soc_from, soc_to, battery_kwh)
      return unless soc_from && soc_to && battery_kwh

      kwh = ((soc_to - soc_from) * battery_kwh / 100).round(3)
      kwh if kwh.positive?
    end

    # The offsite session of a car that a record of a charge from elsewhere
    # describes, like a receipt: the session that counts in its time, else
    # the proposal in its time, else a new session. A car charges at one
    # station at a time (see ChargingSession::Overlap), so a session in the
    # same time is the same charge. A proposal comes from the rise of the
    # state of charge, which can start before and end after the times of the
    # receipt, so its time counts with PROPOSAL_MARGIN around it.
    def for_charge(car:, started_at:, ended_at: nil)
      ended_at ||= started_at
      entered = offsite.effective.where(car:)
      margin = Car::Rules::PROPOSAL_MARGIN

      entered.overlapping(started_at, ended_at).or(entered.where(started_at:)).order(:started_at).first ||
        proposals.where(car:).overlapping(started_at - margin, ended_at + margin).min_by { (it.started_at - started_at).abs } ||
        offsite.new(car:)
    end

    # The session that counts with the car, the day, the energy and the cost
    # of a new one, or nil. Two charges of a day do not agree in both values,
    # so it is the same charge with another time. An invoice of the month
    # often lists a charge without the time that its own receipt has.
    def twin_of(session)
      return unless session.car_id && session.started_at && session.kwh && session.cost

      offsite.effective.on_dates(session.date..session.date).find_by(car_id: session.car_id, kwh: session.kwh, cost: session.cost)
    end

    # The user dismisses the proposals of the scope at once, for example the
    # charges of a time without receipts. A dismissed proposal does not come
    # back (see #dismiss!). Gives the number of the dismissed proposals.
    def dismiss_all
      proposals.update_all(dismissed: true, assigned_manually: true, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    end

    # Gives each proposal of the car a new estimate from its state of charge,
    # after a change of the capacity of the car. It reads no InfluxDB data.
    def reestimate(car)
      proposals.where(car:).find_each do |proposal|
        proposal.update_columns(kwh: estimate(proposal.soc_from, proposal.soc_to, car.battery_kwh)) # rubocop:disable Rails/SkipsModelValidations
      end
    end
  end

  # An offsite session that the build found and the user did not accept or
  # dismiss yet. A new session that the user enters is no proposal.
  def proposal? = persisted? && offsite? && !assigned_manually? && !dismissed?

  # Whether a record of a charge from elsewhere can describe this proposal: it
  # names the same car and a time within PROPOSAL_MARGIN, like in .for_charge.
  # What the record leaves out does not count.
  def fits_charge?(car: nil, started_at: nil, ended_at: nil)
    return false if car && car != self.car

    times = [started_at, ended_at].compact
    return true if times.empty?

    margin = Car::Rules::PROPOSAL_MARGIN
    overlap?(times.min - margin, times.max + margin)
  end

  # The user dismisses a proposal
  def dismiss!
    update!(dismissed: true)
  end

  # The time in which this offsite session can block a proposal of its car
  # (see #blocks?): its time with PROPOSAL_MARGIN around it, or without an end
  # its whole day, because a session from the history often has its day alone
  def blocked_period
    return date.beginning_of_day...date.next_day.beginning_of_day unless ended_at

    (started_at - Car::Rules::PROPOSAL_MARGIN)...(ended_at + Car::Rules::PROPOSAL_MARGIN)
  end

  # Whether the time of this session reaches into the given times, like the
  # scope .overlapping
  def overlap?(from, to) = started_at < to && (ended_at || started_at) > from

  # Whether a rise of the car of this session lies in its #blocked_period.
  # `rise` is a proposal or a ChargingSession::OffsiteDetection::Rise.
  def near?(rise)
    period = blocked_period
    car_id == rise.car_id && rise.overlap?(period.begin, period.end)
  end

  # Whether a rise of the car of this session lies in its time. The session
  # needs an end.
  def during?(rise) = car_id == rise.car_id && rise.overlap?(started_at, ended_at)

  # Whether this session has the state of charge of the rise
  def own_rise?(rise) = soc_from == rise.soc_from.to_d && soc_to == rise.soc_to.to_d

  # Whether a rise of the state of charge is the charge of this offsite
  # session, so it gives no proposal. The margin of #blocked_period is there
  # to find the rise of the session. A session with an end and a state of
  # charge has its rise already, so another rise in the margin is a charge of
  # its own, like a second stop on a trip.
  def blocks?(rise)
    return false unless near?(rise)
    return true unless ended_at && soc_from

    during?(rise) || own_rise?(rise)
  end

  private

  def remove_blocked_proposals
    period = blocked_period
    nearby = self.class.proposals.where(car_id:).where.not(id:).overlapping(period.begin, period.end)
    nearby.select { blocks?(it) }.each(&:delete)
  end
end
