import { Controller } from "@hotwired/stimulus"

// Fills form fields from the selected <option>'s data attributes.
// Each data-prefill-<name> attribute targets the element whose id is
// <name> with dashes as underscores (data-prefill-run-name -> #run_name).
export default class extends Controller {
  apply() {
    const option = this.element.selectedOptions[0]
    if (!option) return
    for (const [key, value] of Object.entries(option.dataset)) {
      if (!key.startsWith("prefill") || key === "prefill") continue
      const id = key
        .slice("prefill".length)
        .replace(/([A-Z])/g, "_$1")
        .toLowerCase()
        .replace(/^_/, "")
      const field = document.getElementById(id)
      if (!field) continue
      field.value = value
      field.dispatchEvent(new Event("input", { bubbles: true }))
      field.dispatchEvent(new Event("change", { bubbles: true }))
    }
  }
}
