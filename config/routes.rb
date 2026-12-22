# == Route Map
#
# Routes for application:
#                            Prefix Verb             URI Pattern                                                             Controller#Action
#                      health_check GET              /up(.:format)                                                           health#show
#                skip_browser_check GET              /skip-browser-check(.:format)                                           application#skip_browser_check
#                            helios GET              /helios(.:format)                                                       helios#show
#                          manifest GET              /manifest.webmanifest                                                   manifest#show
#                          lookbook                  /lookbook                                                               Lookbook::Engine
#                     lockup_unlock GET              /lockup/unlock(.:format)                                                lockup#unlock
#                            unlock POST             /lockup/unlock(.:format)                                                lockup#unlock
#                               mcp POST             /mcp(.:format)                                                          mcp#handle
#                                   GET              /mcp(.:format)                                                          mcp_info#show
#                                   DELETE|PUT|PATCH /mcp(.:format)                                                          mcp#unsupported_method
#                                   GET              /.well-known/oauth-protected-resource(.:format)                         oauth/metadata#protected_resource
#                                   GET              /.well-known/oauth-protected-resource/mcp(.:format)                     oauth/metadata#protected_resource
#                                   GET              /.well-known/oauth-authorization-server(.:format)                       oauth/metadata#authorization_server
#                                   GET              /.well-known/openid-configuration(.:format)                             oauth/metadata#openid_configuration
#                    oauth_register POST             /oauth/register(.:format)                                               oauth/registrations#create
#                   oauth_authorize GET              /oauth/authorize(.:format)                                              oauth/authorizations#new
#                                   POST             /oauth/authorize(.:format)                                              oauth/authorizations#create
#                       oauth_token POST             /oauth/token(.:format)                                                  oauth/tokens#create
#                           outlook GET              /outlook(.:format)                                                      outlook/home#index
#                      outlook_full GET              /outlook/full(.:format)                                                 outlook/home#index {range: "full"}
#               outlook_price_chart GET              /outlook/price_chart(.:format)                                          outlook/price_charts#show
#                     outlook_chart GET              /outlook/:id(.:format)                                                  outlook/charts#show {id: /inverter_power|outdoor_temp/}
#                                   GET              /forecast(.:format)                                                     redirect(301, path: /outlook)
#                                   GET              /forecast/*rest                                                         redirect(301, path: /outlook/%{rest})
#                  cars_fuel_prices GET              /cars(/:car)/savings/fuel_prices(/:timeframe)(.:format)                 cars/fuel_prices#index {car: /\d/, timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                      cars_savings GET              /cars(/:car)/savings(/:timeframe)(.:format)                             cars/savings#index {car: /\d/, timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#              heatpump_fuel_prices GET              /heatpump/savings/fuel_prices(/:timeframe)(.:format)                    heatpump/savings#fuel_prices {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                  heatpump_savings GET              /heatpump/savings(/:timeframe)(.:format)                                heatpump/savings#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                      balance_home GET              /(:sensor_name)(/:timeframe)(/:compare)(.:format)                       balance/home#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/, compare: /(?-mix:by_month|by_quarter|by_season)/}
#                     balance_stats GET              /stats/:sensor_name(/:timeframe)(.:format)                              balance/stats#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                    balance_charts GET              /charts/:sensor_name(/:timeframe)(/:compare)(.:format)                  balance/charts#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/, compare: /(?-mix:by_month|by_quarter|by_season)/}
#                     heatpump_home GET              /heatpump(/:sensor_name)(/:timeframe)(/:compare)(.:format)              heatpump/home#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/, compare: /(?-mix:by_month|by_quarter|by_season)/}
#                    heatpump_stats GET              /heatpump/stats/:sensor_name(/:timeframe)(.:format)                     heatpump/stats#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                   heatpump_charts GET              /heatpump/charts/:sensor_name(/:timeframe)(/:compare)(.:format)         heatpump/charts#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/, compare: /(?-mix:by_month|by_quarter|by_season)/}
#                     inverter_home GET              /inverter(/:sensor_name)(/:timeframe)(/:compare)(.:format)              inverter/home#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/, compare: /(?-mix:by_month|by_quarter|by_season)/}
#                    inverter_stats GET              /inverter/stats/:sensor_name(/:timeframe)(.:format)                     inverter/stats#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                   inverter_charts GET              /inverter/charts/:sensor_name(/:timeframe)(/:compare)(.:format)         inverter/charts#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/, compare: /(?-mix:by_month|by_quarter|by_season)/}
#                        house_home GET              /house(/:sensor_name)(/:timeframe)(/:compare)(.:format)                 house/home#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/, compare: /(?-mix:by_month|by_quarter|by_season)/}
#                       house_stats GET              /house/stats/:sensor_name(/:timeframe)(.:format)                        house/stats#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                      house_charts GET              /house/charts/:sensor_name(/:timeframe)(/:compare)(.:format)            house/charts#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/, compare: /(?-mix:by_month|by_quarter|by_season)/}
#                         cars_home GET              /cars(/:car)(/:sensor_name)(/:timeframe)(/:compare)(.:format)           cars/home#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/, car: /(?-mix:\d)|guest/, sensor_name: /(?!(?:\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all)\b)[a-z]\w*/, compare: /(?-mix:by_month|by_quarter|by_season)/}
#                        cars_stats GET              /cars(/:car)/stats(/:sensor_name)(/:timeframe)(.:format)                cars/stats#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/, car: /(?-mix:\d)|guest/, sensor_name: /(?!(?:\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all)\b)[a-z]\w*/}
#                       cars_charts GET              /cars(/:car)/charts/:sensor_name(/:timeframe)(/:compare)(.:format)      cars/charts#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/, car: /(?-mix:\d)|guest/, sensor_name: /(?!(?:\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all)\b)[a-z]\w*/, compare: /(?-mix:by_month|by_quarter|by_season)/}
#                             tiles GET              /tiles/:sensor_name(/:timeframe)(.:format)                              tiles#show {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                          insights GET              /insights/:sensor_name(/:timeframe)(.:format)                           insights#index {timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                           summary GET              /summaries/:date(.:format)                                              summaries#show
#                         summaries DELETE           /summaries(.:format)                                                    summaries#reset
#                        essentials GET              /essentials(.:format)                                                   essentials#index
#              details_amortization GET              /amortization/details(.:format)                                         amortization#details
#              returns_amortization GET              /amortization/returns(.:format)                                         amortization#returns
#              content_amortization GET              /amortization/content(.:format)                                         amortization#content
#                      amortization GET              /amortization(.:format)                                                 amortization#show
#                                   PATCH            /amortization(.:format)                                                 amortization#update
#                                   PUT              /amortization(.:format)                                                 amortization#update
#                             top10 GET              /top10(/:period)(/:sensor_name)(/:calc)(/:sort)(.:format)               top10#index {period: /day|week|month|year/, calc: /sum|max|avg|min/, sort: /asc|desc/}
#                       top10_chart GET              /top10-chart/:period/:sensor_name/:calc/:sort(.:format)                 top10_chart#index {period: /day|week|month|year/, calc: /sum|max|avg|min/, sort: /asc|desc/}
#                       new_session GET              /login(.:format)                                                        sessions#new
#                          sessions POST             /login(.:format)                                                        sessions#create
#                           session DELETE           /logout(.:format)                                                       sessions#destroy
#                            locale PATCH            /locale(.:format)                                                       locales#update
#                                   PUT              /locale(.:format)                                                       locales#update
#              latest_notifications GET              /notifications/latest(.:format)                                         notifications#latest
#         mark_as_read_notification PATCH            /notifications/:id/mark_as_read(.:format)                               notifications#mark_as_read
#                     notifications GET              /notifications(.:format)                                                notifications#index
#                      notification GET              /notifications/:id(.:format)                                            notifications#show
#                      registration GET              /registration(/:status)(.:format)                                       registration#show
#             registration_required GET              /registration-required(.:format)                                        registration_required#show
#                        sponsoring GET              /sponsoring(.:format)                                                   sponsorings#show
#             snooze_outdated_stack POST             /outdated-stack/snooze(.:format)                                        outdated_stack#snooze
#                                   GET              /favicon.ico(.:format)                                                  redirect(301, /favicon-196.png)
#                                   GET              /apple-touch-icon.png(.:format)                                         redirect(301, /apple-icon-180.png)
#                                   GET              /apple-touch-icon-precomposed.png(.:format)                             redirect(301, /apple-icon-180.png)
#               edit_settings_plant GET              /settings/plant(.:format)                                               settings/plants#edit
#                    settings_plant PATCH            /settings/plant(.:format)                                               settings/plants#update
#                                   PUT              /settings/plant(.:format)                                               settings/plants#update
#                  edit_settings_ai GET              /settings/ai(.:format)                                                  settings/ai#edit
#                       settings_ai PATCH            /settings/ai(.:format)                                                  settings/ai#update
#                                   PUT              /settings/ai(.:format)                                                  settings/ai#update
#              edit_settings_system GET              /settings/system(.:format)                                              settings/systems#edit
#          section_settings_sensors GET              /settings/sensors/:section(.:format)                                    settings/sensors#section
#             edit_settings_sensors GET              /settings/sensors(.:format)                                             settings/sensors#edit
#                  settings_sensors PATCH            /settings/sensors(.:format)                                             settings/sensors#update
#                                   PUT              /settings/sensors(.:format)                                             settings/sensors#update
#                  settings_tariffs GET              /settings/tariffs(.:format)                                             settings/tariffs#show
#                   settings_prices GET              /settings/prices(/:name)(.:format)                                      settings/prices#index {name: /electricity|feed_in/}
#                                   GET              /settings/prices(.:format)                                              settings/prices#index
#                                   POST             /settings/prices(.:format)                                              settings/prices#create
#                new_settings_price GET              /settings/prices/new(.:format)                                          settings/prices#new
#               edit_settings_price GET              /settings/prices/:id/edit(.:format)                                     settings/prices#edit
#                    settings_price GET              /settings/prices/:id(.:format)                                          settings/prices#show
#                                   PATCH            /settings/prices/:id(.:format)                                          settings/prices#update
#                                   PUT              /settings/prices/:id(.:format)                                          settings/prices#update
#                                   DELETE           /settings/prices/:id(.:format)                                          settings/prices#destroy
#            edit_settings_heatpump GET              /settings/heatpump(.:format)                                            settings/heatpumps#edit
#                 settings_heatpump PATCH            /settings/heatpump(.:format)                                            settings/heatpumps#update
#                                   PUT              /settings/heatpump(.:format)                                            settings/heatpumps#update
#        settings_heatpump_payments GET              /settings/heatpump_payments(.:format)                                   settings/heatpump_payments#index
#                                   POST             /settings/heatpump_payments(.:format)                                   settings/heatpump_payments#create
#     new_settings_heatpump_payment GET              /settings/heatpump_payments/new(.:format)                               settings/heatpump_payments#new
#    edit_settings_heatpump_payment GET              /settings/heatpump_payments/:id/edit(.:format)                          settings/heatpump_payments#edit
#         settings_heatpump_payment PATCH            /settings/heatpump_payments/:id(.:format)                               settings/heatpump_payments#update
#                                   PUT              /settings/heatpump_payments/:id(.:format)                               settings/heatpump_payments#update
#                                   DELETE           /settings/heatpump_payments/:id(.:format)                               settings/heatpump_payments#destroy
#                     settings_cars GET              /settings/cars(.:format)                                                settings/cars#index
#                 edit_settings_car GET              /settings/cars/:id/edit(.:format)                                       settings/cars#edit
#                      settings_car PATCH            /settings/cars/:id(.:format)                                            settings/cars#update
#                                   PUT              /settings/cars/:id(.:format)                                            settings/cars#update
#                   settings_places GET              /settings/places(.:format)                                              settings/places#index
#               edit_settings_place GET              /settings/places/:id/edit(.:format)                                     settings/places#edit
#                    settings_place PATCH            /settings/places/:id(.:format)                                          settings/places#update
#                                   PUT              /settings/places/:id(.:format)                                          settings/places#update
#                                   DELETE           /settings/places/:id(.:format)                                          settings/places#destroy
#             settings_car_payments GET              /settings/car_payments(.:format)                                        settings/car_payments#index
#                                   POST             /settings/car_payments(.:format)                                        settings/car_payments#create
#          new_settings_car_payment GET              /settings/car_payments/new(.:format)                                    settings/car_payments#new
#         edit_settings_car_payment GET              /settings/car_payments/:id/edit(.:format)                               settings/car_payments#edit
#              settings_car_payment PATCH            /settings/car_payments/:id(.:format)                                    settings/car_payments#update
#                                   PUT              /settings/car_payments/:id(.:format)                                    settings/car_payments#update
#                                   DELETE           /settings/car_payments/:id(.:format)                                    settings/car_payments#destroy
#    visibility_settings_cash_flows PATCH            /settings/cash_flows/visibility(.:format)                               settings/cash_flows#visibility
#               settings_cash_flows GET              /settings/cash_flows(.:format)                                          settings/cash_flows#index
#                                   POST             /settings/cash_flows(.:format)                                          settings/cash_flows#create
#            new_settings_cash_flow GET              /settings/cash_flows/new(.:format)                                      settings/cash_flows#new
#           edit_settings_cash_flow GET              /settings/cash_flows/:id/edit(.:format)                                 settings/cash_flows#edit
#                settings_cash_flow PATCH            /settings/cash_flows/:id(.:format)                                      settings/cash_flows#update
#                                   PUT              /settings/cash_flows/:id(.:format)                                      settings/cash_flows#update
#                                   DELETE           /settings/cash_flows/:id(.:format)                                      settings/cash_flows#destroy
#                          settings GET              /settings(.:format)                                                     settings/overviews#show
#                              more GET              /more(.:format)                                                         more#show
#                     cars_location GET              /cars/location/:car(.:format)                                           cars/locations#show {car: /\d+/}
#                   cars_place_name GET              /cars/places/:place/name(.:format)                                      cars/place_names#show {place: /\d+/}
#                cars_place_tooltip GET              /cars(/:car)/places/:place/tooltip/:timeframe(.:format)                 cars/place_tooltips#show {car: /\d/, timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                    cars_place_map GET              /cars(/:car)/places/map(/:timeframe)(.:format)                          cars/place_maps#index {car: /\d/, timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#               cars_visited_places GET              /cars(/:car)/places(/:timeframe)(.:format)                              cars/visited_places#index {car: /\d/, timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                       cars_visits GET              /cars(/:car)(/places/:place)/visits(/:timeframe)(.:format)              cars/visits#index {car: /\d/, place: /\d+/, timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#                 cars_spot_tooltip GET              /cars(/:car)/charging_sessions/spots/:spot/tooltip/:timeframe(.:format) cars/spot_tooltips#show {car: /(?-mix:\d)|guest/, timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#         cars_charging_session_map GET              /cars(/:car)/charging_sessions/offsite(/:timeframe)/map(.:format)       cars/charging_session_maps#index {car: /(?-mix:\d)|guest/, timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#            cars_charging_sessions GET              /cars(/:car)/charging_sessions(/:kind)(/:timeframe)(.:format)           cars/charging_sessions#index {car: /(?-mix:\d)|guest/, kind: /wallbox|offsite/, timeframe: /\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}|P\d{1,2}H|\d{4}-\d{2}-\d{2}|P\d{1,3}D|\d{4}-W\d{2}|\d{4}-\d{2}|P\d{1,2}M|\d{4}|P\d{1,2}Y|now|day|week|month|year|all/}
#     dismiss_cars_charging_session PATCH            /cars/charging_sessions/:id/dismiss(.:format)                           cars/charging_sessions#dismiss
#    dismiss_cars_charging_sessions PATCH            /cars/charging_sessions/dismiss(.:format)                               cars/charging_sessions#dismiss_all
#     address_cars_charging_session POST             /cars/charging_sessions/:id/address(.:format)                           cars/charging_session_addresses#create
#    address_cars_charging_sessions POST             /cars/charging_sessions/address(.:format)                               cars/charging_session_addresses#create
#                                   POST             /cars/charging_sessions(.:format)                                       cars/charging_sessions#create
#         new_cars_charging_session GET              /cars/charging_sessions/new(.:format)                                   cars/charging_sessions#new
#        edit_cars_charging_session GET              /cars/charging_sessions/:id/edit(.:format)                              cars/charging_sessions#edit
#             cars_charging_session PATCH            /cars/charging_sessions/:id(.:format)                                   cars/charging_sessions#update
#                                   PUT              /cars/charging_sessions/:id(.:format)                                   cars/charging_sessions#update
#                                   DELETE           /cars/charging_sessions/:id(.:format)                                   cars/charging_sessions#destroy
#                              root GET              /                                                                       balance/home#index
#  turbo_recede_historical_location GET              /recede_historical_location(.:format)                                   turbo/native/navigation#recede
#  turbo_resume_historical_location GET              /resume_historical_location(.:format)                                   turbo/native/navigation#resume
# turbo_refresh_historical_location GET              /refresh_historical_location(.:format)                                  turbo/native/navigation#refresh
#
# Routes for Lookbook::Engine:
#                Prefix Verb URI Pattern              Controller#Action
#                 cable      /cable                   #<ActionCable::Server::Base:0x000000012fa06ab0 @config=#<ActionCable::Server::Configuration:0x000000012fa06b00 @log_tags=[], @connection_class=#<Proc:0x000000012c727a90 /Users/ledermann/.local/share/mise/installs/ruby/4.0.7/lib/ruby/gems/4.0.0/gems/lookbook-2.3.15/lib/lookbook/cable/cable.rb:48 (lambda)>, @worker_pool_size=4, @disable_request_forgery_protection=false, @allow_same_origin_as_host=true, @filter_parameters=[], @health_check_application=#<Proc:0x000000012c728f30 /Users/ledermann/.local/share/mise/installs/ruby/4.0.7/lib/ruby/gems/4.0.0/gems/actioncable-8.1.4/lib/action_cable/server/configuration.rb:32 (lambda)>, @cable={"adapter" => "async"}, @mount_path=nil, @logger=#<ActiveSupport::BroadcastLogger:0x000000012d9edb98 @broadcasts=[#<ActiveSupport::Logger:0x000000012de413c0 @level=0, @progname=nil, @default_formatter=#<Logger::Formatter:0x000000012da41838 @datetime_format=nil>, @formatter=#<ActiveSupport::Logger::SimpleFormatter:0x000000012d9ee598 @datetime_format=nil, @thread_key="activesupport_tagged_logging_tags:7376">, @logdev=#<Logger::LogDevice:0x000000012de42310 @shift_period_suffix="%Y%m%d", @shift_size=104857600, @shift_age=1, @filename="/Users/ledermann/Projects/solectrus/solectrus/log/development.log", @dev=#<File:/Users/ledermann/Projects/solectrus/solectrus/log/development.log>, @binmode=false, @reraise_write_errors=[], @skip_header=false, @mon_data=#<Monitor:0x000000012de42270>, @mon_data_owner_object_id=6008>, @level_override={}, @local_level_key=:logger_thread_safe_level_6016>], @progname="Broadcast">>, @mutex=#<Monitor:0x000000012fa06a10>, @pubsub=nil, @worker_pool=nil, @event_loop=nil, @remote_connections=nil>
#         lookbook_home GET  /                        lookbook/application#index
#   lookbook_page_index GET  /pages(.:format)         lookbook/pages#index
#         lookbook_page GET  /pages/*path(.:format)   lookbook/pages#show
#     lookbook_previews GET  /previews(.:format)      lookbook/previews#index
#      lookbook_preview GET  /preview/*path(.:format) lookbook/previews#show
#      lookbook_inspect GET  /inspect/*path(.:format) lookbook/inspector#show
# lookbook_embed_lookup GET  /embed(.:format)         lookbook/embeds#lookup
#        lookbook_embed GET  /embed/*path(.:format)   lookbook/embeds#show
#                       GET  /*path(.:format)         lookbook/application#not_found

# Routing constraints that defer sensor validation to request time
# This avoids loading Sensor::Registry when routes.rb is parsed
class SensorConstraint
  def initialize(method_name)
    @method_name = method_name
  end

  def matches?(request)
    sensor_name = request.params[:sensor_name]&.to_sym
    return true unless sensor_name

    sensor = Sensor::Registry.find(sensor_name)
    sensor&.public_send(@method_name) || false
  end
end

Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get 'up' => 'health#show', :as => :health_check
  get 'skip-browser-check', to: 'application#skip_browser_check'
  get 'helios', to: 'helios#show', as: :helios

  # Rendered by Rails, so the theme colors stay in one place (ThemeConfig).
  # format: false keeps the dot in the path instead of parsing an extension.
  get 'manifest.webmanifest',
      to: 'manifest#show',
      as: :manifest,
      format: false

  mount Lookbook::Engine, at: '/lookbook' if Rails.env.development?

  scope :lockup do
    get 'unlock', to: 'lockup#unlock', as: :lockup_unlock
    post 'unlock', to: 'lockup#unlock'
  end

  # MCP endpoint plus the OAuth 2.1 server protecting it, see
  # config/routes/mcp.rb
  draw :mcp

  get '/outlook', to: 'outlook/home#index', as: :outlook
  # The full outlook, while /outlook shows today and tomorrow
  get '/outlook/full', to: 'outlook/home#index', as: :outlook_full, defaults: { range: 'full' }

  scope :outlook, module: :outlook do
    get '/price_chart', to: 'price_charts#show', as: :outlook_price_chart
    get '/:id',
        to: 'charts#show',
        as: :outlook_chart,
        constraints: {
          id: /inverter_power|outdoor_temp/,
        }
  end

  # The page was called Forecast before. Bookmarks and the start page of an
  # installed app keep working.
  get '/forecast', to: redirect(path: '/outlook')
  get '/forecast/*rest', to: redirect(path: '/outlook/%{rest}'), format: false

  # The savings of the cars against a combustion car, with the selected car
  # in front. Before the home pages, because the car page would take
  # "savings" as the name of its sensor of the same name.
  scope :cars, module: :cars, as: :cars do
    get '(:car)/savings/fuel_prices(/:timeframe)',
        to: 'fuel_prices#index',
        as: :fuel_prices,
        constraints: { car: CarSelection::CAR, timeframe: Timeframe::REGEX }
    get '(:car)/savings(/:timeframe)',
        to: 'savings#index',
        as: :savings,
        constraints: { car: CarSelection::CAR, timeframe: Timeframe::REGEX }
  end

  # The savings of the heat pump against a heating that burns oil or gas.
  # Before the home pages, because the heat pump page would take "savings"
  # as the name of its sensor of the same name.
  get '/heatpump/savings/fuel_prices(/:timeframe)',
      to: 'heatpump/savings#fuel_prices',
      as: :heatpump_fuel_prices,
      constraints: { timeframe: Timeframe::REGEX }
  get '/heatpump/savings(/:timeframe)',
      to: 'heatpump/savings#index',
      as: :heatpump_savings,
      constraints: { timeframe: Timeframe::REGEX }

  constraints SensorConstraint.new(:chart_enabled?) do
    constraints timeframe: Timeframe::REGEX do
      # A chart of the total timeframe can compare the years month by month or
      # quarter by quarter, which the path says as a segment of its own
      # (".../all/by_month"). The segment is optional and spelled out by the
      # constraint, so one route answers every way of reading the chart and
      # `url_for` writes the segment rather than a query parameter.
      compare = { compare: Sensor::Chart::YearComparison.regex }

      # Balance
      get '/(/:sensor_name)(/:timeframe)(/:compare)',
          to: 'balance/home#index',
          as: :balance_home,
          constraints: compare
      get '/stats/:sensor_name(/:timeframe)',
          to: 'balance/stats#index',
          as: :balance_stats
      get '/charts/:sensor_name(/:timeframe)(/:compare)',
          to: 'balance/charts#index',
          as: :balance_charts,
          constraints: compare

      # The other home pages. The car page has the selected car or the guests
      # in front (see CarSelection).
      #
      # A page whose live view has no chart has no sensor in the address of
      # its live view and its stats: /cars/now. A sensor name is never a
      # timeframe, so the timeframe takes the place of the missing sensor.
      sensor_name_not_timeframe = /(?!(?:#{Timeframe::REGEX.source})\b)[a-z]\w*/

      (Sensor::HomePage.all - [:balance]).each do |item|
        with_car = item == :cars
        with_sensor = Sensor::HomePage.live_chart?(item)

        car = with_car ? '(/:car)' : ''
        stats_sensor = with_sensor ? '/:sensor_name' : '(/:sensor_name)'
        constraints = {
          car: (CarSelection::CAR_OR_GUEST if with_car),
          sensor_name: (sensor_name_not_timeframe unless with_sensor),
        }.compact

        get "/#{item}#{car}(/:sensor_name)(/:timeframe)(/:compare)",
            to: "#{item}/home#index",
            as: :"#{item}_home",
            constraints: constraints.merge(compare)
        get "/#{item}#{car}/stats#{stats_sensor}(/:timeframe)",
            to: "#{item}/stats#index",
            as: :"#{item}_stats",
            constraints: constraints
        get "/#{item}#{car}/charts/:sensor_name(/:timeframe)(/:compare)",
            to: "#{item}/charts#index",
            as: :"#{item}_charts",
            constraints: constraints.merge(compare)
      end

      # Tiles
      get '/tiles/:sensor_name(/:timeframe)', to: 'tiles#show', as: :tiles

      # Insights. A sensor without a trend has none, like the electricity
      # price, whose chart has no value to add up over a period.
      constraints SensorConstraint.new(:trendable?) do
        get '/insights/:sensor_name(/:timeframe)',
            to: 'insights#index',
            as: :insights
      end

      # The trends of a page, which the sheet of the insights opens with
      get '/trends/:timeframe', to: 'trends#index', as: :trends
    end
  end

  resources :summaries, only: :show, param: :date
  delete '/summaries', to: 'summaries#reset'

  resources :essentials, only: :index

  resource :amortization, only: %i[show update], controller: :amortization do
    get :details, on: :member
    get :returns, on: :member
    # The calculation, lazily loaded into the detail frame of any of the views
    # above (which one it is rides along as :view)
    get :content, on: :member
  end

  constraints period: /day|week|month|year/,
              calc: /sum|max|avg|min/,
              sort: /asc|desc/ do
    constraints SensorConstraint.new(:top10_enabled?) do
      get '/top10/(:period)/(:sensor_name)/(:calc)/(:sort)',
          to: 'top10#index',
          as: :top10
      get '/top10-chart/:period/:sensor_name/:calc/:sort',
          to: 'top10_chart#index',
          as: :top10_chart
    end
  end

  get '/login', to: 'sessions#new', as: :new_session
  post '/login', to: 'sessions#create', as: :sessions
  delete '/logout', to: 'sessions#destroy', as: :session

  resource :locale, only: :update

  resources :notifications, only: %i[index show] do
    collection { get :latest }
    member { patch :mark_as_read }
  end
  get '/registration/(:status)', to: 'registration#show', as: :registration
  get '/registration-required',
      to: 'registration_required#show',
      as: :registration_required
  get '/sponsoring', to: 'sponsorings#show', as: :sponsoring
  get '/outdated-stack', to: 'outdated_stack#show', as: :outdated_stack
  post '/outdated-stack/snooze', to: 'outdated_stack#snooze', as: :snooze_outdated_stack

  get '/favicon.ico', to: redirect('/favicon-196.png')
  get '/apple-touch-icon.png', to: redirect('/apple-icon-180.png')
  get '/apple-touch-icon-precomposed.png',
      to: redirect('/apple-icon-180.png')

  scope :settings, as: :settings, module: 'settings' do
    resource :plant, only: %i[edit update], path_names: { edit: '' }
    resource :ai, only: %i[edit update], controller: :ai, path_names: { edit: '' }
    resource :system, only: :edit, path_names: { edit: '' }
    resource :sensors, only: %i[edit update], path_names: { edit: '' } do
      get ':section', action: :section, as: :section
    end

    resource :tariffs, only: :show
    resources :prices, constraints: { name: Regexp.union(Price.names.keys) } do
      get '(:name)', on: :collection, action: :index, as: ''
    end

    resources :bonuses, except: :show

    resource :heatpump, only: %i[edit update], path_names: { edit: '' }
    resources :heatpump_payments, except: :show
    resources :cars, only: %i[index edit update]
    resources :places, only: %i[index edit update destroy]
    resources :car_payments, except: :show

    resources :cash_flows, except: :show do
      patch :visibility, on: :collection
    end
  end
  get '/settings', to: 'settings/overviews#show', as: :settings

  # The tab More of a phone: the pages and items beyond the tab bar
  get '/more', to: 'more#show', as: :more
  get '/more/appearance', to: 'more#appearance', as: :appearance

  # The pages of the car page beside its sensor pages
  scope :cars, module: :cars, as: :cars do
    # The location of a car on a map in the live view
    get 'location/:car',
        to: 'locations#show',
        as: :location,
        constraints: { car: /\d+/ }

    # The tooltip of a place on the map of the places, with the selected car.
    # The place has no constraint, so the map can build the address with
    # ":id" in place of the id.
    get '(:car)/places/:place/tooltip/:timeframe',
        to: 'place_tooltips#show',
        as: :place_tooltip,
        constraints: { car: CarSelection::CAR, timeframe: Timeframe::REGEX }

    # The name of a place without an address, for the timeline of a day
    get 'places/:place/name', to: 'place_names#show', as: :place_name, constraints: { place: /\d+/ }

    # The places of the cars on a map, with the selected car in front
    get '(:car)/places/map(/:timeframe)',
        to: 'place_maps#index',
        as: :place_map,
        constraints: { car: CarSelection::CAR, timeframe: Timeframe::REGEX }

    # The places of the cars, each with its visits, with the selected car in
    # front
    get '(:car)/places(/:timeframe)',
        to: 'visited_places#index',
        as: :visited_places,
        constraints: { car: CarSelection::CAR, timeframe: Timeframe::REGEX }

    # The visits of the cars at the places, with the selected car and the
    # selected place in front
    get '(:car)(/places/:place)/visits(/:timeframe)',
        to: 'visits#index',
        as: :visits,
        constraints: { car: CarSelection::CAR, place: /\d+/, timeframe: Timeframe::REGEX }

    # The tooltip of a spot on the map of the offsite sessions, with the car
    # filter of the list. The spot has no constraint, so the map can build the
    # address with ":id" in place of the id.
    get '(:car)/charging_sessions/spots/:spot/tooltip/:timeframe',
        to: 'spot_tooltips#show',
        as: :spot_tooltip,
        constraints: { car: CarSelection::CAR_OR_GUEST, timeframe: Timeframe::REGEX }

    # The offsite sessions on a map over their list, with the car filter of
    # the list
    get '(:car)/charging_sessions/offsite(/:timeframe)/map',
        to: 'charging_session_maps#index',
        as: :charging_session_map,
        constraints: { car: CarSelection::CAR_OR_GUEST, timeframe: Timeframe::REGEX }

    # The list of the charging sessions, with the selected car or the guest in
    # front. Without a kind, it shows all sessions. Before the resources, so
    # the list keeps the name.
    get '(:car)/charging_sessions(/:kind)(/:timeframe)',
        to: 'charging_sessions#index',
        as: :charging_sessions,
        constraints: {
          car: CarSelection::CAR_OR_GUEST,
          kind: Regexp.union(ChargingSession.kinds.keys),
          timeframe: Timeframe::REGEX,
        }

    resources :charging_sessions, except: %i[index show] do
      # The user dismisses a proposal of the build, or all of the list
      patch :dismiss, on: :member
      patch :dismiss, on: :collection, action: :dismiss_all

      # The form checks an address while the user edits it, the form of a
      # saved session at the session. A POST keeps the address out of the URL,
      # so no access log shows it.
      post :address, on: :member, controller: :charging_session_addresses, action: :create
      post :address, on: :collection, controller: :charging_session_addresses, action: :create
    end
  end

  root to: 'balance/home#index'
end
