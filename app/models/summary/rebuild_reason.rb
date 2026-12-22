# Why the days of the summaries build again, so the progress of the build can
# tell it (see Summary::Builder::Component). Each entry has a reason and its
# days, the newest entry first.
#
# An entry ends before the day of the change. The running day builds again and
# again anyway, so it says nothing about a reason.
module Summary::RebuildReason
  # - update: a new version calculates in another way
  # - config: another configuration of the sensors or the time zone
  # - dynamic_price: a change of a dynamic price or of its period
  # - price_tiers: a change of the price tiers, their windows or their period
  # - car: a new car, or another period of use of a car
  # - home: another home
  # - reset: a reset in the system settings
  ALL = %i[update config dynamic_price price_tiers car home reset].freeze
  public_constant :ALL

  # Older entries go. A user rarely makes so many changes before the days
  # are built again.
  LIMIT = 20
  private_constant :LIMIT

  # All days build again, so the older entries no longer count. Without a
  # reason, like at the first start, no entry remains.
  def self.reset(reason)
    Setting.summary_rebuilds = reason ? entries_for(reason, [Rails.configuration.x.installation_date..]) : []
  end

  # `ranges` are the ranges of days that build again
  def self.add(reason, ranges)
    entries = entries_for(reason, ranges)
    return if entries.empty?

    Setting.summary_rebuilds = (entries + Setting.summary_rebuilds).first(LIMIT)
  end

  # The reason of the newest entry with one of the days, or nil
  def self.for(days)
    entry = Setting.summary_rebuilds.find do |rebuild|
      range = Date.parse(rebuild['from'])..Date.parse(rebuild['to'])
      days.any? { |day| range.cover?(day) }
    end

    entry && ALL.find { it.to_s == entry['reason'] }
  end

  def self.entries_for(reason, ranges)
    raise ArgumentError, "Unknown reason: #{reason}" if ALL.exclude?(reason)

    ranges.filter_map do |range|
      to = [range.end, Date.yesterday].compact.min
      { 'reason' => reason.to_s, 'from' => range.begin.iso8601, 'to' => to.iso8601 } if range.begin <= to
    end
  end
  private_class_method :entries_for
end
