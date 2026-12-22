# The days whose summaries a change of the tariff makes wrong (#6250): of the
# electricity price or of the grid fee. A summary stores the energy per tier
# of each (see Sensor::SummaryTiers), so a change of the tiers, of the windows
# or of the start of a price with tiers deletes the summaries of its days.
# They build again through the missing days, like after a reset. A change of an amount alone changes
# nothing, because the summaries hold energy, not money.
#
# A change of the holidays of a price with tiers deletes the summaries of
# the days that become a holiday or stop being one.
#
# A dynamic price (see PriceDynamic) has its money in the summaries. A
# change to or from a dynamic entry, a new or a deleted dynamic entry, a new
# start or another sensor of its spot prices deletes the summaries of its
# days as well. The money cannot be calculated again from daily values.
module Price::Invalidation
  # The summaries of the days of a price entry before and after its change
  def self.price_changed(price)
    starts = [price.starts_at, price.starts_at_before_last_save].compact
    if dynamic_change?(price, starts)
      delete(days_around(price, starts), reason: :dynamic_price)
    elsif relevant_change?(price, starts)
      delete(days_around(price, starts), reason: :price_tiers)
    elsif price.tiered? && price.saved_change_to_holidays?
      before, after = price.saved_change_to_holidays
      delete(Price::Holiday.dates((before - after) | (after - before), days_around(price, starts)), reason: :price_tiers)
    end
  end

  # The start and the windows decide the tier of a time. A change of the
  # number of tiers changes the windows as well, because each tier above 1
  # has windows (see PriceTiers).
  def self.relevant_change?(price, starts)
    return false unless price.tierable?

    tiered_before = price.attribute_before_last_save('tier_amounts').present?
    changed = moved?(price) || windows_changed?(price)
    changed && (price.tiered? || tiered_before || neighbor?(price, starts, Price.tiered))
  end
  private_class_method :relevant_change?

  # A new, deleted or moved entry, a switch to or from a dynamic price, or
  # another sensor of the spot prices, where the entry or a neighbor is
  # dynamic
  def self.dynamic_change?(price, starts)
    return false unless price.dynamicable?

    changed = moved?(price) || price.saved_change_to_dynamic? || sensor_changed?(price)
    changed && (price.dynamic? || price.attribute_before_last_save('dynamic') || neighbor?(price, starts, Price.where(dynamic: true)))
  end
  private_class_method :dynamic_change?

  # Another sensor reads other spot prices
  def self.sensor_changed?(price)
    price.dynamic? && price.saved_change_to_spot_sensor?
  end
  private_class_method :sensor_changed?

  def self.moved?(price)
    price.destroyed? || price.previously_new_record? || price.saved_change_to_starts_at?
  end
  private_class_method :moved?

  # The form can give the windows in another order than before (see
  # Price::TierSchedule.from_windows). Another order alone is no change.
  def self.windows_changed?(price)
    return false unless price.saved_change_to_tier_windows?

    before, after = price.saved_change_to_tier_windows.map { |list| Array(list).map { it.to_h.stringify_keys }.tally }
    before != after
  end
  private_class_method :windows_changed?

  # The entry before a moved, new or deleted entry ends on another day, so
  # its days change as well. These are the entry before the earlier start
  # and the entries between the two starts. An older entry keeps its days.
  # Whether one of them is in `scope`, like the prices with tiers. #and
  # keeps the name, which #merge would replace by the names of the scope.
  def self.neighbor?(price, starts, scope)
    others = Price.where(name: price.name).where.not(id: price.id)
    from = others.where(starts_at: ..starts.min).maximum(:starts_at)
    others.and(scope).exists?(starts_at: from...starts.max)
  end
  private_class_method :neighbor?

  # The days from the start of the entry, before or after the change, to the
  # start of the entry after. A day before the earlier start keeps its entry,
  # so its tiers stay as they were.
  def self.days_around(price, starts)
    others = Price.where(name: price.name).where.not(id: price.id)
    to = others.where(starts_at: starts.max.next_day..).minimum(:starts_at)&.prev_day

    starts.min..[to, Date.current].compact.min
  end
  private_class_method :days_around

  def self.delete(dates, reason:)
    Summary.invalidate!(dates, reason:)
  end
  private_class_method :delete

  # The state of the prices, a hash of all their rows, so each save and each
  # delete changes it. A build of the summaries reads it before it queries
  # InfluxDB and again before it writes, and drops its days if it differs
  # (see Sensor::Summarizer#persist). The feed-in price counts as well,
  # because the charging sessions of the build store a cost with it. The
  # table has a few rows.
  def self.revision
    Price.pick(Arel.sql("md5(string_agg(prices::text, ',' ORDER BY id))"))
  end

  # A change of a price and the writes of a build of the summaries wait for
  # each other until the first one commits. So a build cannot write the
  # tiers of a tariff that a change replaced in the meantime. A change of a
  # bonus or of the car of a session waits as well, so the sessions of the
  # build get their part of the bonus (see Bonus and
  # ChargingSession::Repricing). PostgreSQL names an advisory lock by a number,
  # so the number comes from the name of the table.
  def self.lock
    Price.connection.execute("SELECT pg_advisory_xact_lock(hashtext('prices'))")
  end
end
