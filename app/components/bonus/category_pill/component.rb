# What a bonus is for, as a Ui::Badge: a consumer or the contract (see Bonus).
# It is green, like each income.
class Bonus::CategoryPill::Component < ViewComponent::Base
  # `remove_path:` gives the pill a small x, see Ui::Badge
  def initialize(category:, remove_path: nil)
    super()
    @category = category
    @remove_path = remove_path
  end

  def call
    render Ui::Badge::Component.new(color: :green, remove_path: @remove_path).with_content(Bonus.human_enum_name(:category, @category))
  end
end
