# The page of a new installation before the first measurements arrive: the
# logo pulses, and a hidden frame asks for the page every 3 seconds. Once
# the data is there, the page shows the dashboard (see the controller). An
# empty list or chart takes Ui::EmptyState instead.
class WaitingForData::Component < ViewComponent::Base
end
