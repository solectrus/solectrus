# Whether the readings of a car rule out a charge on a day (see
# Car::DayTimeline), so the page offers no entry of one.
#
# A charge shows as a rise of the state of charge above its lowest reading
# before. A rise of SOC_NOISE is no charge, but a slow charge can rise by a
# point from one reading to the next, so the steps add up. Only a drive can
# hide a charge: the car charged on the road and arrived with less than
# before. This needs a gap of more than MAX_DRIVE_GAP and a distance that takes
# more than the state of charge fell. A short distance takes too little to hide
# a charge of MIN_OFFSITE_RISE, the smallest one that counts without a
# connection. Without the odometer, each fall in such a gap can be a drive.
#
# Without two readings, nothing is ruled out. On the running day one is enough:
# nothing tells of a charge yet, and the next reading shows one.
class Car::DayTimeline::NoCharge
  # `soc` and `odometer` are [[Time, value], ...], from the last reading
  # before the day to the first one after it. `odometer` is nil without the
  # sensor. `today` is whether the day still runs.
  def initialize(soc:, odometer:, today: false)
    @soc = soc
    @odometer = odometer && Sensor::MeterReadings.new(odometer).call
    @today = today
  end

  def call = enough_readings? && !rise? && @soc.each_cons(2).none? { |before, after| hidden?(before, after) }

  private

  def enough_readings? = @today ? @soc.any? : @soc.many?

  def rise?
    lowest = Float::INFINITY
    @soc.any? do |_, value|
      lowest = [lowest, value].min
      value - lowest > Car::Rules::SOC_NOISE
    end
  end

  # Whether a drive between two readings can hide a charge
  def hidden?((from, from_value), (to, to_value))
    return false if to - from <= Car::Rules::MAX_DRIVE_GAP

    fall = from_value - to_value
    return fall > Car::Rules::SOC_NOISE unless @odometer

    distance = Car::DayTimeline.odometer_rise(@odometer, from, to)
    distance.nil? || (distance * Car::Rules::MAX_DRAIN) - fall >= Car::Rules::MIN_OFFSITE_RISE
  end
end
