import { Controller } from "@hotwired/stimulus";

/*
  One calendar for a From and To pair of date fields, which picks a single
  date for whichever field opened it, so each end of a range is set on its
  own. A From alone works too, so a form asking for one day gets the same
  calendar. The fields stay what the form sends and can still be typed in.
  Days are "YYYY-MM-DD" read as UTC, and today comes from the server, so the
  browser's own zone can't shift a day.

  The heading zooms out to a year's months and then to twelve years, and a
  pick there zooms back in, a year to its months and a month to its days,
  since paging a month at a time is slow over a long history.

  It opens as a field takes focus, in the top layer so a dialog can't clip
  it, and closes once a day is picked; on a touch screen the browser's own
  picker is kept, as it is easier to use there.
*/
export default class extends Controller {
  static targets = [ "calendar", "month", "zoom", "previous", "next", "dayGrid", "day", "monthGrid", "monthCell", "yearGrid", "yearCell",
    "status", "from", "to" ];
  static values = { weekStart: Number, today: String };

  connect() {
    this.enhanced = matchMedia("(pointer: fine)").matches;
    if (!this.enhanced) return;

    const locale = document.documentElement.lang || undefined;
    this.label = new Intl.DateTimeFormat(locale, { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });
    this.monthLabel = new Intl.DateTimeFormat(locale, { month: "long", year: "numeric", timeZone: "UTC" });
    this.monthName = new Intl.DateTimeFormat(locale, { month: "short", timeZone: "UTC" });
    this.field = this.fromTarget;
    // So the stylesheet drops the browser's own picker button, which would open a second calendar.
    this.element.dataset.calendar = "popup";
    this.outside = event => { if (!this.within(event.target)) this.close(); };
    this.reposition = () => this.place();
  }

  disconnect() {
    this.close();
  }

  // On focus as well as click, so tabbing into a field opens it too. Moving
  // to the pair's other field while open turns the calendar to that one.
  open(event) {
    if (!this.enhanced || this.returning) return;

    // Firefox opens its own picker on a click in the field.
    if (event.type === "click") event.preventDefault();
    const field = event.currentTarget;
    if (this.isOpen && field === this.field) return;

    this.field = field;
    this.show();
    if (!this.isOpen) {
      this.calendarTarget.showPopover();
      document.addEventListener("pointerdown", this.outside, true);
      window.addEventListener("resize", this.reposition);
      window.addEventListener("scroll", this.reposition, true);
    }
    this.place();
  }

  // Alt+Down, as a select's list opens, moves into the calendar; other keys still edit the field.
  openWithKeyboard(event) {
    if (!(event.altKey && event.key === "ArrowDown")) return;

    event.preventDefault();
    this.open(event);
    if (this.isOpen) this.focusDay();
  }

  close() {
    if (!this.isOpen) return;

    this.calendarTarget.hidePopover();
    document.removeEventListener("pointerdown", this.outside, true);
    window.removeEventListener("resize", this.reposition);
    window.removeEventListener("scroll", this.reposition, true);
  }

  // Closes only the calendar, so a menu or dialog around it stays open.
  escape(event) {
    if (event.key !== "Escape" || !this.isOpen) return;

    event.preventDefault();
    event.stopPropagation();
    this.close();
    this.refocus();
  }

  // So a calendar left open can't cover whatever focus moved on to.
  leave(event) {
    if (event.relatedTarget && !this.within(event.relatedTarget)) this.close();
  }

  // Not the whole element: a form's own button, such as Apply, would sit
  // under the open calendar and could never be reached while it stayed open.
  within(node) {
    return [ this.calendarTarget, ...this.fields ].some(element => element.contains(node));
  }

  previousPage() {
    this.page(-1);
  }

  nextPage() {
    this.page(1);
  }

  page(direction) {
    this.focused = this.clamp(this.shiftMonth(this.focused, direction * { day: 1, month: 12, year: 144 }[this.mode]));
    if (this.mode === "day") this.focused = this.clamp(`${this.focused.slice(0, 7)}-01`);
    this.render();
  }

  // Back round to days from years, so the heading is the only control needed.
  zoomOut() {
    this.mode = { day: "month", month: "year", year: "day" }[this.mode];
    this.render();
  }

  // A year or month zooms in rather than being picked whole, since each field
  // holds a single day.
  pick(event) {
    const key = event.currentTarget.dataset.date;
    if (this.mode === "day") {
      this.field.value = key;
      // As the browser's own picker does, so the form hears of it.
      this.field.dispatchEvent(new Event("input", { bubbles: true }));
      this.field.dispatchEvent(new Event("change", { bubbles: true }));
      this.close();
      this.refocus();
      return;
    }

    const [year, month] = this.mode === "year" ? [ key, this.focused.slice(5, 7) ] : key.split("-");
    this.focused = this.clamp(this.withMonth(this.focused, `${year}-${month}`));
    this.mode = this.mode === "year" ? "month" : "day";
    this.render();
    this.focusDay();
  }

  clear() {
    this.field.value = "";
    this.field.dispatchEvent(new Event("change", { bubbles: true }));
  }

  // So a typed date and the calendar never disagree.
  typed(event) {
    if (!this.enhanced || event.currentTarget !== this.field) return;

    this.show();
  }

  // The keys of the ARIA date picker pattern, so keyboard users find them
  // where every other date grid puts them.
  navigate(event) {
    const move = (this.mode === "day" ? this.dayMoves(event) : this.cellMoves())[event.key];
    if (!move) return;

    // From the cell with focus, which a click may have left elsewhere.
    const from = event.target.closest("[data-date]")?.dataset.date;
    let focused = this.focused;
    if (from && from !== this.key(this.focused)) focused = from.length === 10 ? from : this.withMonth(this.focused, from);
    event.preventDefault();
    this.focused = this.clamp(move(focused));
    this.render();
    this.focusDay();
  }

  dayMoves(event) {
    return {
      ArrowLeft: day => this.shiftDay(day, -1),
      ArrowRight: day => this.shiftDay(day, 1),
      ArrowUp: day => this.shiftDay(day, -7),
      ArrowDown: day => this.shiftDay(day, 7),
      Home: day => this.shiftDay(day, -this.weekday(day)),
      End: day => this.shiftDay(day, 6 - this.weekday(day)),
      PageUp: day => this.shiftMonth(day, event.shiftKey ? -12 : -1),
      PageDown: day => this.shiftMonth(day, event.shiftKey ? 12 : 1)
    };
  }

  cellMoves() {
    const cell = this.mode === "month" ? 1 : 12;
    const by = cells => day => this.shiftMonth(day, cells * cell);
    const column = day => this.cellIndex(day) % 3;
    return {
      ArrowLeft: by(-1),
      ArrowRight: by(1),
      ArrowUp: by(-3),
      ArrowDown: by(3),
      Home: day => by(-column(day))(day),
      End: day => by(2 - column(day))(day),
      PageUp: by(-12),
      PageDown: by(12)
    };
  }

  focusDay() {
    this.cells.find(cell => cell.dataset.date === this.key(this.focused))?.focus();
  }

  // Flagged, so taking focus back doesn't open the calendar again.
  refocus() {
    this.returning = true;
    this.field.focus();
    this.returning = false;
  }

  // The field's date, or the other's, so its end of the range is near, or today.
  show() {
    const other = this.fields.find(field => field !== this.field);
    this.mode = "day";
    this.focused = this.clamp(this.field.value || other?.value || this.todayValue);
    this.render();
  }

  // Above the field it opened from where it fits, since a pair's other field
  // usually sits below and would be covered; otherwise below where it fits,
  // and failing both, on whichever side has more room. Kept inside the window.
  place() {
    if (!this.isOpen) return;

    const margin = 8;
    const gap = 4;
    const field = this.field.getBoundingClientRect();
    const { width, height } = this.calendarTarget.getBoundingClientRect();
    const above = field.top - gap - margin;
    const below = window.innerHeight - field.bottom - gap - margin;
    const up = height <= above || (height > below && above > below);
    const top = up ? field.top - gap - height : field.bottom + gap;
    const left = Math.min(Math.max(field.left, margin), document.documentElement.clientWidth - margin - width);
    Object.assign(this.calendarTarget.style, { position: "fixed", top: `${top}px`, left: `${left}px` });
  }

  render() {
    const navFocused = [ this.previousTarget, this.nextTarget ].includes(document.activeElement);
    this.dayGridTarget.style.visibility = this.mode === "day" ? "" : "hidden";
    this.dayGridTarget.inert = this.mode !== "day";
    this.monthGridTarget.hidden = this.mode !== "month";
    this.yearGridTarget.hidden = this.mode !== "year";
    const [unit, next] = { day: [ "month", "months" ], month: [ "year", "years" ], year: [ "12 years", "days" ] }[this.mode];
    this.previousTarget.setAttribute("aria-label", `Previous ${unit}`);
    this.nextTarget.setAttribute("aria-label", `Next ${unit}`);
    this.zoomTarget.textContent = `, show ${next}`;
    const name = this.field.labels?.[0]?.textContent.trim();
    this.calendarTarget.setAttribute("aria-label", name ? `Choose ${name} date` : "Choose a date");
    this.statusTarget.textContent = `Pick a ${this.mode}.`;
    if (this.mode === "day") this.renderDays();
    else this.renderCells();
    // A button disabled under focus drops it to the page, where Escape and
    // the grid's keys no longer reach the calendar; the day keeps it inside.
    if (navFocused && document.activeElement.disabled !== false) this.focusDay();
  }

  renderDays() {
    const view = this.focused.slice(0, 7);
    const first = `${view}-01`;
    this.monthTarget.textContent = this.monthLabel.format(new Date(`${first}T00:00:00Z`));
    this.previousTarget.disabled = Boolean(this.min) && this.shiftMonth(view, -1) < this.min.slice(0, 7);
    this.nextTarget.disabled = this.shiftMonth(view, 1) > this.max.slice(0, 7);

    const start = this.shiftDay(first, -this.weekday(first));
    this.dayTargets.forEach((button, index) => {
      const day = this.shiftDay(start, index);
      button.dataset.date = day;
      button.textContent = Number(day.slice(8));
      button.setAttribute("aria-label", this.label.format(new Date(`${day}T00:00:00Z`)));
      button.disabled = this.clamp(day) !== day;
      this.toggle(button, "outside", day.slice(0, 7) !== view);
      this.mark(button, day);
    });
  }

  // A year's months, or twelve years ending on the last one allowed, so
  // the first page shown is the one most likely wanted.
  renderCells() {
    const year = Number(this.focused.slice(0, 4));
    const first = this.mode === "month" ? `${year}-01` : `${this.firstYear(year)}-01`;
    const keys = this.cells.map((_, index) => {
      const month = this.shiftMonth(first, index * (this.mode === "month" ? 1 : 12));
      return this.mode === "month" ? month : month.slice(0, 4);
    });
    this.monthTarget.textContent = this.mode === "month" ? String(year) : `${keys[0]} – ${keys[keys.length - 1]}`;
    this.previousTarget.disabled = Boolean(this.min) && this.min >= this.bounds(keys[0])[0];
    this.nextTarget.disabled = this.max <= this.bounds(keys[keys.length - 1])[1];

    this.cells.forEach((button, index) => {
      const key = keys[index];
      const [start, end] = this.bounds(key);
      button.dataset.date = key;
      if (this.mode === "month") {
        const date = new Date(`${start}T00:00:00Z`);
        button.textContent = this.monthName.format(date);
        button.setAttribute("aria-label", this.monthLabel.format(date));
      } else {
        button.textContent = key;
        button.removeAttribute("aria-label");
      }
      button.disabled = start > this.max || Boolean(this.min && end < this.min);
      this.mark(button, key);
    });
  }

  // One roving tab stop, so Tab leaves the grid in a single step.
  mark(button, key) {
    const selected = Boolean(this.field.value) && key === this.key(this.field.value);
    this.toggle(button, "selected", selected);
    this.toggle(button, "today", key === this.key(this.todayValue));
    button.tabIndex = key === this.key(this.focused) ? 0 : -1;
    button.closest("[role=gridcell]").setAttribute("aria-selected", String(selected));
  }

  toggle(element, name, on) {
    if (on) element.dataset[name] = "";
    else delete element.dataset[name];
  }

  clamp(day) {
    if (day > this.max) return this.max;
    if (this.min && day < this.min) return this.min;
    return day;
  }

  // The pair's where a form limits only one field, as both ends share it.
  get min() {
    return this.field.min || this.fields.map(field => field.min).find(Boolean) || null;
  }

  // Never past today: every date here is of something that has happened.
  get max() {
    const max = this.field.max || [ ...this.fields ].reverse().map(field => field.max).find(Boolean);
    return max && max < this.todayValue ? max : this.todayValue;
  }

  get fields() {
    return [ ...this.fromTargets, ...this.toTargets ];
  }

  get cells() {
    return { day: this.dayTargets, month: this.monthCellTargets, year: this.yearCellTargets }[this.mode];
  }

  key(day) {
    return day.slice(0, { day: 10, month: 7, year: 4 }[this.mode]);
  }

  bounds(key) {
    if (key.length === 4) return [ `${key}-01-01`, `${key}-12-31` ];
    if (key.length === 7) return [ `${key}-01`, this.shiftDay(`${this.shiftMonth(key, 1)}-01`, -1) ];
    return [ key, key ];
  }

  // Cut to the month's length, so the 31st lands on a shorter month's last
  // day rather than spilling into the next.
  withMonth(day, target) {
    const month = target.length === 4 ? `${target}-${day.slice(5, 7)}` : target;
    const length = Number(this.bounds(month)[1].slice(8));
    return `${month}-${String(Math.min(Number(day.slice(8)), length)).padStart(2, "0")}`;
  }

  firstYear(year) {
    const last = Number(this.max.slice(0, 4));
    return year - ((((year - last + 11) % 12) + 12) % 12);
  }

  cellIndex(day) {
    return this.mode === "month" ? Number(day.slice(5, 7)) - 1 : Number(day.slice(0, 4)) - this.firstYear(Number(day.slice(0, 4)));
  }

  get isOpen() {
    return this.hasCalendarTarget && this.calendarTarget.matches(":popover-open");
  }

  weekday(day) {
    return (new Date(`${day}T00:00:00Z`).getUTCDay() - this.weekStartValue + 7) % 7;
  }

  shiftDay(day, days) {
    const date = new Date(`${day}T00:00:00Z`);
    date.setUTCDate(date.getUTCDate() + days);
    return this.iso(date);
  }

  // Cut to the month's length as withMonth is, so paging from the 31st
  // doesn't skip a shorter month.
  shiftMonth(value, months) {
    const [year, month, day] = value.split("-").map(Number);
    const target = new Date(Date.UTC(year, month - 1 + months, 1));
    if (!day) return this.iso(target).slice(0, 7);

    const length = new Date(Date.UTC(target.getUTCFullYear(), target.getUTCMonth() + 1, 0)).getUTCDate();
    target.setUTCDate(Math.min(day, length));
    return this.iso(target);
  }

  iso(date) {
    return date.toISOString().slice(0, 10);
  }
}
