# The address of a list with another filter, for the previews of
# Ui::FilterBar and Ui::FilterLink. The controller of a filtered list gives
# its views `filter_path` (see FilteredList). A preview has no such
# controller, so its template adds this module to the view, and the
# links lead to the list of the cash flows.
#
#   - singleton_class.include(PreviewFilterPath)
module PreviewFilterPath
  def filter_path(other) = settings_cash_flows_path(other.to_params)
end
