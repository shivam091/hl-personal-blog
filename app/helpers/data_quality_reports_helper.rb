# encoding: UTF-8

module DataQualityReportsHelper
  def missing_days_class(missing, recorded:)
    case
    when !recorded
      "text-slate-500"
    when missing.zero?
      "text-emerald-700"
    else
      "text-amber-700"
    end
  end
end
