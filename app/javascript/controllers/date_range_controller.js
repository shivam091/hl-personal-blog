import { Controller } from "@hotwired/stimulus"

/*
  Picks a range on one calendar, first day then last, into the From and To
  fields, which stay what the form sends and can still be typed in. Days are
  "YYYY-MM-DD" read as UTC, and today comes from the server, so the browser's
  own zone can't shift a day.
*/
export default class extends Controller {
  static targets = [ "calendar", "month", "next", "day", "status", "from", "to" ]
  static values = { weekStart: Number, today: String }

  connect() {
    this.label = new Intl.DateTimeFormat(document.documentElement.lang || undefined,
      { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "UTC" })
    this.monthLabel = new Intl.DateTimeFormat(document.documentElement.lang || undefined,
      { month: "long", year: "numeric", timeZone: "UTC" })
    this.read()
    this.picking = false
    this.focused = this.clamp(this.to || this.from || this.todayValue)
    this.view = this.focused.slice(0, 7)
    this.calendarTarget.hidden = false
    this.render()
  }

  previousMonth() {
    this.showMonth(this.shiftMonth(this.view, -1))
  }

  nextMonth() {
    this.showMonth(this.shiftMonth(this.view, 1))
  }

  // The first pick starts a range and fills both fields with that day, so
  // Apply then means that one day; the second closes it, either way round.
  pick(event) {
    const day = event.currentTarget.dataset.date
    if (this.picking) {
      [this.from, this.to] = day < this.from ? [day, this.from] : [this.from, day]
      this.picking = false
    } else {
      this.from = this.to = day
      this.picking = true
    }
    this.focused = day
    this.hovered = event.currentTarget
    this.write()
    this.render()
  }

  // The cell, not its day: cells are refilled as months are paged, so the
  // preview follows whatever day is under the pointer now. Only a pointer
  // that moved counts: the browser fires its own events at one resting over
  // a grid the keys just repainted, which would take the preview back.
  preview(event) {
    const at = `${event.clientX},${event.clientY}`
    if (at === this.pointer) return

    this.pointer = at
    this.hovered = event.currentTarget
    if (this.picking) this.paint()
  }

  endPreview() {
    this.hovered = null
    if (this.picking) this.paint()
  }

  // A day typed into either field is shown, and ends any pick under way.
  typed() {
    this.read()
    this.picking = false
    if (this.from || this.to) this.focused = this.clamp(this.to || this.from)
    this.view = this.focused.slice(0, 7)
    this.render()
  }

  // The grid's keys, as a date picker's: arrows by day and week, Home and End
  // to the week's ends, Page Up and Down by month, with Shift by year.
  navigate(event) {
    const moves = {
      ArrowLeft: () => this.shiftDay(this.focused, -1),
      ArrowRight: () => this.shiftDay(this.focused, 1),
      ArrowUp: () => this.shiftDay(this.focused, -7),
      ArrowDown: () => this.shiftDay(this.focused, 7),
      Home: () => this.shiftDay(this.focused, -this.weekday(this.focused)),
      End: () => this.shiftDay(this.focused, 6 - this.weekday(this.focused)),
      PageUp: () => this.shiftMonth(this.focused, event.shiftKey ? -12 : -1),
      PageDown: () => this.shiftMonth(this.focused, event.shiftKey ? 12 : 1)
    }
    const move = moves[event.key]
    if (!move) return

    // From the day with focus, which a click may have left elsewhere than the last pick.
    const from = event.target.closest("[data-date]")
    if (from) this.focused = from.dataset.date

    event.preventDefault()
    // The keys take the preview over from the pointer until it moves again.
    this.hovered = null
    this.focused = this.clamp(move())
    this.view = this.focused.slice(0, 7)
    this.render()
    this.dayTargets.find(day => day.dataset.date === this.focused).focus()
  }

  showMonth(month) {
    this.view = month
    const first = `${month}-01`
    if (this.focused.slice(0, 7) !== month) this.focused = this.clamp(first)
    this.render()
  }

  read() {
    this.from = this.fromTarget.value || null
    this.to = this.toTarget.value || null
    if (this.from && this.to && this.from > this.to) [this.from, this.to] = [this.to, this.from]
  }

  write() {
    this.fromTarget.value = this.from || ""
    this.toTarget.value = this.to || ""
  }

  render() {
    const [year, month] = this.view.split("-").map(Number)
    const first = new Date(Date.UTC(year, month - 1, 1))
    this.monthTarget.textContent = this.monthLabel.format(first)
    this.nextTarget.disabled = this.shiftMonth(this.view, 1) > this.max.slice(0, 7)

    const start = this.shiftDay(this.iso(first), -this.weekday(this.iso(first)))
    this.dayTargets.forEach((button, index) => {
      const day = this.shiftDay(start, index)
      button.dataset.date = day
      button.textContent = Number(day.slice(8))
      button.setAttribute("aria-label", this.label.format(new Date(`${day}T00:00:00Z`)))
      button.disabled = day > this.max
      button.tabIndex = day === this.focused ? 0 : -1
      this.toggle(button, "outside", day.slice(0, 7) !== this.view)
      this.toggle(button, "today", day === this.todayValue)
    })
    this.paint()
  }

  // Only the range's marks, so a hover repaints without relabelling.
  paint() {
    const hovered = this.picking ? (this.hovered?.dataset.date || this.focused) : null
    const end = hovered || this.to
    const [low, high] = this.from && end ? [this.from, end].sort() : [this.from, this.from]
    this.dayTargets.forEach(button => {
      const day = button.dataset.date
      let range = null
      if (day === this.from || (!this.picking && day === this.to)) {
        range = day === low ? "start" : "end"
      } else if (low && day > low && day < high) {
        range = this.picking ? "preview" : "middle"
      } else if (day === hovered) {
        range = "preview"
      }
      for (const mark of [ "start", "end", "middle", "preview" ]) this.toggle(button, mark, range === mark)
      button.closest("[role=gridcell]").setAttribute("aria-selected", String(range !== null && range !== "preview"))
    })
    this.statusTarget.textContent = this.picking ? "Now pick the last day." : "Pick the first day, then the last."
  }

  toggle(element, name, on) {
    if (on) element.dataset[name] = ""
    else delete element.dataset[name]
  }

  clamp(day) {
    return day > this.max ? this.max : day
  }

  get max() {
    return this.toTarget.max || this.todayValue
  }

  weekday(day) {
    return (new Date(`${day}T00:00:00Z`).getUTCDay() - this.weekStartValue + 7) % 7
  }

  shiftDay(day, days) {
    const date = new Date(`${day}T00:00:00Z`)
    date.setUTCDate(date.getUTCDate() + days)
    return this.iso(date)
  }

  // By month for a "YYYY-MM", or to the same day of it, cut to its length, for a day.
  shiftMonth(value, months) {
    const [year, month, day] = value.split("-").map(Number)
    const target = new Date(Date.UTC(year, month - 1 + months, 1))
    if (!day) return this.iso(target).slice(0, 7)

    const length = new Date(Date.UTC(target.getUTCFullYear(), target.getUTCMonth() + 1, 0)).getUTCDate()
    target.setUTCDate(Math.min(day, length))
    return this.iso(target)
  }

  iso(date) {
    return date.toISOString().slice(0, 10)
  }
}
