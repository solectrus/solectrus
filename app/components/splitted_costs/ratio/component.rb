# The share of PV in the energy of a consumer or of the battery: the figure
# above a bar of PV and grid. `grid_ratio` is the share of the grid in percent.
class SplittedCosts::Ratio::Component < ViewComponent::Base
  def initialize(grid_ratio:)
    super()
    @grid_ratio = grid_ratio
  end

  def pv_ratio = 100 - @grid_ratio

  def segments = Ui::ShareBar::Component.segments('bg-sensor-pv' => pv_ratio, 'bg-sensor-grid' => @grid_ratio)
end
