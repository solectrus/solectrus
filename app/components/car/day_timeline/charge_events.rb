# The charging sessions of the timeline of a day and the times plugged in
# (see Car::DayTimeline::Component), with their tooltips
module Car::DayTimeline::ChargeEvents
  # An event for each charging session, from its start to its end. Like the
  # time plugged in, a charge that runs on at now or over midnight is open at
  # that end, and a charge from before midnight is open at its start.
  def charge_events(lane)
    lane.charges.map do |charge|
      session = charge.session
      from, to = charge.span
      open = session.ongoing? || clock.ends_after?(to)

      Car::DayTimeline::Event.new(
        kind: :charge,
        from:,
        to:,
        pauses: charge.pauses,
        title: t(session.offsite? ? '.charge_offsite' : '.charge_wallbox'),
        lines: [time_text((from unless clock.starts_before?(from)), (to unless open)), *offsite_place(session)].compact,
        parts: charge_parts(charge),
        notes: charge_notes(charge),
        badge: charge_badge(session),
        estimated: charge.estimated?,
        **charge_links(session),
      )
    end
  end

  # An event for each time in which the car was plugged in but did not
  # charge. A time that runs on at now or over midnight is open at that end,
  # so its tooltip names no end. A time plugged in before midnight is open at
  # its start.
  def plugged_events(lane)
    charges = lane.charges.map(&:span)
    lane.plugged.map do |from, to|
      open = timeline.now?(to) || clock.ends_after?(to)
      Car::DayTimeline::Event.new(
        kind: :plugged,
        from:,
        to:,
        title: t('.plugged'),
        lines: [plugged_time(from, to, charges, open:, continued: clock.starts_before?(from))].compact,
      )
    end
  end

  private

  # Why the time of a charge is an estimate, what its data lacks, and
  # where a charge from the day before counts, like in the figures beside the
  # timeline
  def charge_notes(charge)
    [
      (t('.estimated') if charge.estimated?),
      (t('.gap') if charge.gaps.any?),
      (t('.started_before') if started_before?(charge.session)),
    ].compact
  end

  # The times of a time plugged in that no other event tells: not the end of
  # the charge before it, nor the start of the charge after it, nor an open
  # end
  def plugged_time(from, to, charges, open:, continued:)
    time_text((from unless continued || charges.any? { it.last == from }), (to unless open || charges.any? { it.first == to }))
  end

  # The energy, the PV share, the state of charge and the cost. The title
  # names the wallbox or offsite, so the share of the grid needs no row of
  # its own. A session without the power splitter has no share.
  def charge_parts(charge)
    session = charge.session
    [
      [t('.energy'), energy_text(session)],
      ([t('.pv_share'), pv_text(session)] if pv_text(session)),
      soc_part(session.soc_from, session.soc_to),
      *cost_parts(charge),
    ].compact
  end

  # The cost, and with a bonus of the supplier how it comes about, because
  # the bonus can lower the cost below zero (see Bonus::SessionDiscount). The
  # amounts add up as shown (see RoundedSum).
  def cost_parts(charge)
    cost = charge.session.cost
    return [] unless cost
    return [[t('.cost'), money(cost)]] if charge.bonus.round(2).zero?

    amounts = RoundedSum.new([cost + charge.bonus, -charge.bonus], rest: 0, unit: :money)
    [t('.cost_without_bonus'), t('sensors.grid_bonus_short'), t('.cost')].zip([*amounts.parts, amounts.sum].map { money(it, **amounts.options) })
  end

  def money(amount, **) = Sensor::ValueFormatter.new(amount, unit: Sensor::Registry[:total_costs].unit, **).to_s

  # Whether a session counts for the day before
  def started_before?(session) = session.started_at < clock.beginning

  # The energy above the bar, and below it where it charged. A session
  # from the day before has none, so the texts add up to the figures of the
  # day.
  def charge_badge(session)
    return if started_before?(session)

    { amount: session.kwh.to_f, unit: 'kWh', **(session.offsite? ? offsite_detail(session) : { detail: t('.home') }) }
  end

  # The town of the address, which only the admin sees, like in the tooltip
  # (see #offsite_place). `general` stands for all towns if they have no
  # room.
  def offsite_detail(session)
    town = Place::PostalAddress.town_in(session.address) if helpers.admin?
    { detail: town || t('.offsite'), general: t('.offsite') }
  end

  def energy_text(session)
    Sensor::ValueFormatter.new(session.kwh.to_f * 1000, unit: Sensor::Registry[:wallbox_power].unit, context: :total, scaling: :kilo).to_s
  end

  def pv_text(session)
    percent = session.pv_percent if session.wallbox?
    "#{percent} %" if percent
  end

  # The form of an offsite session, which the admin opens with a click: in
  # the modal on the desktop, in a sheet on a phone. Its list of the day is
  # where the form goes back to.
  def charge_links(session)
    return {} unless session.offsite? && helpers.admin?

    {
      href: helpers.edit_cars_charging_session_path(session, return_to: day_list_path(session)),
      sheet_href: helpers.edit_cars_charging_session_path(session, sheet: 1, return_to: day_list_path(session, sheet: 1)),
    }
  end

  def day_list_path(session, **params)
    helpers.cars_charging_sessions_path(kind: 'offsite', timeframe: timeline.timeframe.to_param, car: session.car_id, **params)
  end

  # Where an offsite session charged, like on the map of the sessions (see
  # ChargingSession::Spot#name_lines). The place is personal data, so only
  # the admin reads it.
  def offsite_place(session)
    return [] unless session.offsite? && helpers.admin?

    ChargingSession::Spot.new(sessions: [session]).name_lines
  end
end
