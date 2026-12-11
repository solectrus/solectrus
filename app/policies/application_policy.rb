#
#         ,/////,
#        //     //            HEY THERE, CURIOUS DEVELOPER!
#       //  . .  //
#      //  (o o)  //          Thanks for looking under the hood!
#     //    \_/    //         SOLECTRUS is proudly open source.
#    //   SOLECTRUS //
#     //           //         Built and maintained by one developer,
#      //         //          sponsorships are what keeps
#       //       //           this project going.
#        //     //
#         '/////'             Before changing this code,
#                             please consider becoming a sponsor:
#
#    - No need to re-patch after every release
#    - Good karma included
#    - Keeps the project alive
#
#    Be a hero, not a pirate:
#    https://solectrus.de/sponsoring
#
class ApplicationPolicy
  include Singleton

  SPONSOR_FEATURES = %i[
    power_splitter
    car
    custom_consumer
    multi_inverter
    relative_timeframe
    trends
    heatpump
    finance_charts
    power_balance_chart
    finance_top10
    mcp
    amortization
  ].freeze
  private_constant :SPONSOR_FEATURES

  SPONSOR_FEATURES.each do |feature|
    define_singleton_method(:"#{feature}?") do
      instance.feature_enabled?(feature)
    end
  end

  def self.feature?(name)
    SPONSOR_FEATURES.include?(name)
  end

  def feature_enabled?(feature)
    SPONSOR_FEATURES.include?(feature) && PremiumStatus.active?
  end
end
