import { Controller } from "@hotwired/stimulus"

/*
  Keeps a checkbox dropdown's button naming what's ticked before the form is
  sent, so a pick reads back before it applies; filters long lists as typed.
*/
export default class extends Controller {
  static targets = [ "summary", "option", "empty" ]
  static values = { none: String, unit: String }

  // One name, or a count, so the button stays a select's size.
  update() {
    const names = this.optionTargets
      .filter(option => option.querySelector("input[type=checkbox]").checked)
      .map(option => option.dataset.label)
    this.summaryTarget.textContent =
      names.length === 0 ? this.noneValue :
      names.length === 1 ? names[0] :
      `${names.length} ${this.unitValue}`
  }

  filter(event) {
    const query = event.target.value.trim().toLowerCase()
    let shown = 0
    this.optionTargets.forEach(option => {
      const match = option.dataset.label.toLowerCase().includes(query)
      option.hidden = !match
      if (match) shown++
    })
    if (this.hasEmptyTarget) this.emptyTarget.hidden = shown > 0
  }

  clear() {
    this.optionTargets.forEach(option => { option.querySelector("input[type=checkbox]").checked = false })
    this.update()
  }

  // Enter in the search box would otherwise send the form half-picked.
  ignoreEnter(event) {
    event.preventDefault()
  }
}
