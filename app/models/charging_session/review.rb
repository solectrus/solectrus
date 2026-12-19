# The sessions to review: the wallbox sessions that are not assigned, and the
# proposals of the offsite sessions (see ChargingSession::Proposal). They count
# for no car until the admin assigns, confirms or dismisses them. The list of a
# kind shows them alone with its review switch, and so does the list of each
# kind (a kind of nil).
module ChargingSession::Review
  extend ActiveSupport::Concern

  class_methods do
    # The sessions to review of a kind, or of each kind with nil. A car
    # narrows the proposals alone (see .review_by_car?), and the guest has
    # none. The filter is the one of .listed.
    def to_review(kind, filter = nil)
      own_proposals =
        case filter
        when nil then proposals
        when :guest then proposals.none
        else proposals.where(car_id: filter)
        end

      case kind&.to_s
      when nil then own_proposals.or(unassigned)
      when 'offsite' then own_proposals
      else unassigned
      end
    end

    # Whether a car or the guest narrows the sessions to review of a kind. A
    # session that is not assigned belongs to no car and can be the charge of
    # any of them, so each selection names it. A proposal has its car, so a car
    # also narrows the list of each kind.
    def review_by_car?(kind) = kind.to_s != 'wallbox'

    # The number of the sessions to review of a kind in the timeframe. A charge
    # over midnight counts once (see .sums).
    def review_count(kind, timeframe:, filter:)
      listed(kind, timeframe:, filter:, review: true).sums.count
    end
  end
end
