# encoding: UTF-8

# One calendar serves both ends of a range; the fields stay what's sent, so
# a date can still be typed in.
module DatePickerHelper
  # Today is the server's, so the browser's own zone can't shift a day.
  def date_picker_data
    {
      controller: "date-picker",
      date_picker_week_start_value: Date.current.beginning_of_week.wday,
      date_picker_today_value: Date.current.iso8601,
      action: "keydown->date-picker#escape focusout->date-picker#leave turbo:before-cache@document->date-picker#close"
    }
  end

  # Opened on focus too, so tabbing in opens it.
  def date_picker_field(end_name)
    {
      date_picker_target: end_name,
      action: "change->date-picker#typed focus->date-picker#open click->date-picker#open keydown->date-picker#openWithKeyboard"
    }
  end
end
