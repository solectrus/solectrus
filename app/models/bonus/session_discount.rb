# What the bonuses of a car (see Bonus) take off the cost of its wallbox
# sessions: each kWh of grid energy that the car charged in the period of a
# bonus gets the same discount. Which charge earned the bonus is not known, so
# each of them gets its part. Without grid energy in the period, all of the
# energy shares it.
#
# An offsite session, a guest charge and a session without a car get nothing.
#
# It answers for the given dates, whose end can be open. A bonus that touches
# them counts with the energy of its whole period.
class Bonus::SessionDiscount
  # A bonus with the energy that shares it
  Share =
    Data.define(:amount, :kwh, :kwh_grid) do
      def of(kwh, kwh_grid)
        self.kwh_grid.positive? ? amount * kwh_grid / self.kwh_grid : amount * kwh / self.kwh
      end
    end
  private_constant :Share

  def initialize(dates)
    @dates = dates
  end

  # The discount for an energy that a car charged on a date. The energy of a
  # session without a grid share counts as grid energy, as in
  # ChargingSession::Cost, and the caller passes it as such.
  def call(car_id, date, kwh, kwh_grid)
    shares.fetch([car_id, date], []).sum(0.0) { it.of(kwh, kwh_grid) }
  end

  private

  # { [car id, date] => [Share, ...] } for each day of the bonuses with a
  # session in their period. The cost of each day of a car asks for its shares,
  # so the hash spares it a search in all bonuses.
  def shares
    @shares ||=
      bonuses.each_with_object({}) do |(car_id, from, to, amount), result|
        days = (from..to).map { [car_id, it] }
        charged = energy.values_at(*days).compact
        next if charged.empty?

        share = Share.new(amount: amount.to_f, kwh: charged.sum(&:first), kwh_grid: charged.sum(&:last))
        days.each { (result[it] ||= []) << share }
      end
  end

  def bonuses = @bonuses ||= Bonus.for_car.where.not(car_id: nil).overlapping(@dates).pluck(:car_id, :period_start, :period_end, :amount)

  # { [car id, date] => [kWh, kWh of the grid] }, with one query for all bonuses
  def energy
    @energy ||= begin
      car_ids, starts, ends = bonuses.transpose
      ChargingSession.wallbox.where(car_id: car_ids.uniq).on_dates(starts.min..ends.max).daily_energy
    end
  end
end
