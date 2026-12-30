# Values that hold for one request (or one job) alone, and that the next one
# must not see. Rails resets them between requests.
class Current < ActiveSupport::CurrentAttributes
  # The names of the cars, see Car.names. A page asks for the display name of
  # each sensor it shows, so the request reads them one time.
  attribute :car_names

  # A visitor sees the cars by their number, without their names (see
  # ApplicationController). The MCP server and the jobs see the names.
  attribute :car_names_hidden

  # The configured cars, see Car.configured. The page, its charts and the
  # summaries ask for them more than once in one request.
  attribute :cars

  # The highest number of tiers of the prices of each name, as
  # { name => count - 1 } (see Price.tier_count_in_use). Every SQL query of
  # the finance sensors asks.
  attribute :tier_count_in_use

  # Whether a price has amounts of its own in some months (see
  # Price.seasons_in_use?)
  attribute :seasons_in_use

  # Whether the grid fee has a flat reduction (see Price.reduction_in_use?)
  attribute :reduction_in_use

  # The categories with a bonus of the supplier (see Bonus.in_use?)
  attribute :bonus_categories

  # The names of the prices with a dynamic entry (see Price.dynamic_names)
  attribute :dynamic_names
end
