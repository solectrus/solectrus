# The drives of the timeline of a day (see Car::DayTimeline::Component), with
# their tooltips
module Car::DayTimeline::DriveEvents
  # An event for each drive. A note tells of a time that the readings leave
  # open: an estimated start after a gap in the readings (see
  # Car::DayTimeline::Drive#earliest_at), a time that does not fit the
  # distance, or a start assumed from the distance, which names no time. Many
  # short drives have such a time, so their bars keep the full color.
  def drive_events(lane)
    lane.drives.map do |drive|
      time = drive_time(drive)
      from = lane.origin(drive)
      to = lane.goal(drive)

      Car::DayTimeline::Event.new(
        kind: :drive,
        from: drive.start,
        to: drive.ended_at,
        title: t('.drive'),
        lines: [time, *route(from&.display_name, to&.display_name)].compact,
        goal: open_goal(time, from, to),
        parts: drive_parts(lane, drive),
        notes: drive_notes(drive),
        badge: ({ amount: drive.distance.to_f, unit: 'km' } if drive.distance),
      )
    end
  end

  private

  def drive_time(drive)
    time_text((drive.started_at || drive.earliest_at unless drive.assumed_start?), (drive.ended_at unless drive.ongoing))
  end

  # A window says already that the start is open, so it hides the note of
  # an estimated start
  def drive_notes(drive)
    [
      (t('.start_estimated') if drive.estimated_start? && !drive.window?),
      (t('.start_assumed') if drive.assumed_start?),
      (t('.window') if drive.window?),
      (t('.too_fast') if drive.too_fast?),
    ].compact
  end

  # The state of charge before and after the drive. An estimated or assumed
  # start stands in, and a drive without a length takes the value before its
  # reading. A drive that runs at now has no distance yet.
  def drive_parts(lane, drive)
    before = lane.soc_at(drive.start < drive.ended_at ? drive.start : drive.ended_at - 1.second)
    after = lane.soc_at(drive.ended_at)

    [
      ([t('.distance'), Sensor::ValueFormatter.new(drive.distance, unit: Sensor::Registry[:car_distance].unit).to_s] if drive.distance),
      soc_part(before, after),
    ].compact
  end

  # The start and the goal of a drive, which only the admin sees (see
  # Car::DayTimeline). A place without a name says nothing, so only the known
  # one of the two stands there, and a drive back to its start has one place.
  def route(from, to)
    from, to = [from, to].map(&:presence)

    if from && to then [from == to ? from : "#{from} → #{to}"]
    elsif from then [t('.route_from', place: from)]
    elsif to then [t('.route_to', place: to)]
    else []
    end
  end

  # Stands for the name of the goal in the lines of an open goal
  PLACEHOLDER = ':place'.freeze
  private_constant :PLACEHOLDER

  # A new place has no address, because SOLECTRUS asks Nominatim only when the
  # user asks for the place (see Place#geocode!). So the tooltip of the drive
  # asks for its name (see Cars::PlaceNamesController).
  def open_goal(time, from, to)
    return unless to&.persisted? && to.display_name.blank? && !to.geocoded? && Place::Nominatim.enabled?

    { url: helpers.cars_place_name_path(place: to), lines: [time, *route(from&.display_name, PLACEHOLDER)] }
  end
end
