# A charging session with the times in which the car charged, as
# Car::DayTimeline::Charges finds them. `gaps` are the [from, to] within the
# spans in which the wallbox sent no data. `bonus` is what a bonus of the
# supplier took off its cost (see Bonus::SessionDiscount).
Car::DayTimeline::Charge = Data.define(:session, :spans, :gaps, :bonus)

class Car::DayTimeline::Charge
  def initialize(gaps: [], bonus: 0.0, **) = super

  # From the start to the end of the session, also over a pause
  def span = [spans.first.first, spans.last.last]

  # [[from, to], ...] of the pauses between the spans, in which the car
  # stayed plugged in (see ChargingSession::Detection::Periods)
  def pauses = spans.each_cons(2).map { |(_, stop), (start, _)| [stop, start] }

  # Whether the times are an estimate: an offsite session without an end
  # charged where the signs of its car tell it (see Car::DayTimeline#estimate)
  def estimated? = session.offsite? && session.ended_at.nil?
end
