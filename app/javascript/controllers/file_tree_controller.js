import { Controller } from "@hotwired/stimulus";

/*
  The tree is drawn again on every folder or page picked, so what was open
  and how far it was scrolled are kept for the tab's session; otherwise each
  click would fold it back to the path the server knows about.
*/
const STORAGE_KEY = "file-tree";

export default class extends Controller {
  static targets = ["item", "scroller", "search", "empty", "toggleAll"];

  connect() {
    const saved = this.saved();
    this.itemTargets.forEach(item => {
      if (saved.open.includes(item.dataset.path) && this.isFolder(item)) this.setOpen(item, true);
    });
    this.scroll = saved.scroll || 0;
    if (this.hasScrollerTarget) this.scrollerTarget.scrollTop = this.scroll;

    const current = this.itemTargets.find(item => item.getAttribute("aria-selected") === "true") || this.itemTargets[0];
    this.focusable(current);
    current?.scrollIntoView({ block: "nearest" });
    this.showToggleAll();
  }

  disconnect() {
    this.save();
  }

  /*
    A tree taken off the page reads as scrolled to the top, too late for
    disconnect to ask it.
  */
  scrolled() {
    this.scroll = this.scrollerTarget.scrollTop;
  }

  toggle(event) {
    event.preventDefault();
    const item = event.currentTarget.closest("[role=treeitem]");
    this.setOpen(item, item.getAttribute("aria-expanded") !== "true");
    this.save();
  }

  toggleAll() {
    if (this.allOpen()) {
      // The top stays open, as a tree folded to nothing shows nothing to pick.
      this.folders().filter(item => item.getAttribute("aria-level") !== "1").forEach(item => this.setOpen(item, false));
    } else {
      this.folders().forEach(item => this.setOpen(item, true));
    }
    this.save();
  }

  /*
    Matches stay visible with every folder above them, opened, so a page
    found deep in the tree shows where it lives.
  */
  filter() {
    const query = this.searchTarget.value.trim().toLowerCase();
    if (!query) {
      this.itemTargets.forEach(item => { item.hidden = false; });
      this.emptyTarget.hidden = true;
      return;
    }

    this.itemTargets.forEach(item => { item.hidden = true; });
    const matches = this.itemTargets.filter(item => item.dataset.name.toLowerCase().includes(query));
    matches.forEach(item => {
      item.hidden = false;
      let parent = this.parentOf(item);
      while (parent) {
        parent.hidden = false;
        this.setOpen(parent, true);
        parent = this.parentOf(parent);
      }
    });
    this.emptyTarget.hidden = matches.length > 0;
    this.showToggleAll();
  }

  keydown(event) {
    const item = event.target.closest("[role=treeitem]");
    if (!item || event.target.tagName === "INPUT") return;

    const visible = this.visibleItems();
    const index = visible.indexOf(item);
    const handlers = {
      ArrowDown: () => this.focus(visible[index + 1]),
      ArrowUp: () => this.focus(visible[index - 1]),
      Home: () => this.focus(visible[0]),
      End: () => this.focus(visible[visible.length - 1]),
      ArrowRight: () => {
        if (!this.isFolder(item)) return;
        if (item.getAttribute("aria-expanded") === "true") this.focus(this.childrenOf(item)[0]);
        else { this.setOpen(item, true); this.save(); }
      },
      ArrowLeft: () => {
        if (this.isFolder(item) && item.getAttribute("aria-expanded") === "true") { this.setOpen(item, false); this.save(); }
        else this.focus(this.parentOf(item));
      },
      Enter: () => this.linkOf(item)?.click(),
      " ": () => this.linkOf(item)?.click()
    };
    const handler = handlers[event.key];
    if (!handler) return;

    event.preventDefault();
    handler();
  }

  /*
    So the keys carry on from where the mouse last picked, not from where
    they last were.
  */
  pick(event) {
    this.focusable(event.currentTarget.closest("[role=treeitem]"));
    this.save();
  }

  setOpen(item, open) {
    item.setAttribute("aria-expanded", String(open));
    const group = item.querySelector(":scope > [role=group]");
    if (group) group.hidden = !open;
  }

  folders() {
    return this.itemTargets.filter(item => this.isFolder(item));
  }

  allOpen() {
    return this.folders().every(item => item.getAttribute("aria-expanded") === "true");
  }

  showToggleAll() {
    if (!this.hasToggleAllTarget) return;
    const open = this.allOpen();
    const label = open ? "Close every folder" : "Open every folder";
    this.toggleAllTarget.title = label;
    this.toggleAllTarget.setAttribute("aria-label", label);
    this.toggleAllTarget.querySelector("[data-expand-icon]").hidden = open;
    this.toggleAllTarget.querySelector("[data-collapse-icon]").hidden = !open;
  }

  isFolder(item) {
    return item.hasAttribute("aria-expanded");
  }

  parentOf(item) {
    return item.parentElement?.closest("[role=treeitem]");
  }

  childrenOf(item) {
    return [...item.querySelectorAll(":scope > [role=group] > [role=treeitem]")].filter(child => !child.hidden);
  }

  linkOf(item) {
    return item.querySelector(":scope > div a");
  }

  /*
    The arrows skip what a reader can't see, filtered out or inside a shut
    folder, so each press lands on a row on screen.
  */
  visibleItems() {
    return this.itemTargets.filter(item => !item.closest("[hidden]"));
  }

  focus(item) {
    if (!item) return;
    this.focusable(item);
    item.focus();
    item.scrollIntoView({ block: "nearest" });
  }

  // One stop on Tab, as a tree is one control; the arrows move inside it.
  focusable(item) {
    this.itemTargets.forEach(other => other.setAttribute("tabindex", other === item ? "0" : "-1"));
  }

  saved() {
    try {
      return JSON.parse(sessionStorage.getItem(STORAGE_KEY)) || { open: [] };
    } catch {
      return { open: [] };
    }
  }

  save() {
    this.showToggleAll();
    const open = this.itemTargets.filter(item => item.getAttribute("aria-expanded") === "true").map(item => item.dataset.path);
    try {
      sessionStorage.setItem(STORAGE_KEY, JSON.stringify({ open, scroll: this.scroll }));
    } catch {
      // Private windows can refuse storage; the tree still works, only unremembered.
    }
  }
}
