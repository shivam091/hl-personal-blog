import { Turbo } from "@hotwired/turbo-rails";
import "controllers";

if ("serviceWorker" in navigator) {
  navigator.serviceWorker.register("/service-worker");
}

/*
  Set here rather than in a controller, since controllers load lazily and a
  click before one arrived would still get the browser's own box. A page
  without the dialog keeps that box, so no confirm is ever skipped.
*/
Turbo.config.forms.confirm = (message, element, submitter) => {
  const dialog = document.getElementById("confirm-dialog");
  if (!dialog) return Promise.resolve(window.confirm(message));

  // A delete can't be taken back, so it's the one shown in red.
  const destructive = element.querySelector?.("input[name='_method']")?.value?.toLowerCase() === "delete";
  const action = submitter?.title || submitter?.textContent?.trim() || "Confirm";

  dialog.querySelector("[data-confirm-message]").textContent = message;
  dialog.querySelector("[data-confirm-action]").textContent = action;
  dialog.dataset.tone = destructive ? "danger" : "default";
  dialog.returnValue = "";
  dialog.showModal();

  return new Promise(resolve => {
    dialog.addEventListener("close", () => resolve(dialog.returnValue === "confirm"), { once: true });
  });
};
