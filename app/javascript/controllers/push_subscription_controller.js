import { Controller } from "@hotwired/stimulus";
import { Turbo } from "@hotwired/turbo-rails";

export default class extends Controller {
  static targets = ["status", "subscribe", "unsubscribe"];
  static values = { publicKey: String, createUrl: String, deleteUrl: String };

  async connect() {
    // Safari only offers push to a web app added to the Home Screen.
    if (!("serviceWorker" in navigator && "PushManager" in window && "Notification" in window)) {
      this.show("Push notifications aren't available in this browser. On iPhone or iPad, add the admin to the Home Screen and open it from there.");
      return;
    }

    this.refresh(await this.currentSubscription());
  }

  async subscribe() {
    const permission = await Notification.requestPermission();
    if (permission !== "granted") {
      this.show("Notifications are blocked for this site. Allow them in the browser's site settings, then try again.");
      return;
    }

    try {
      const registration = await navigator.serviceWorker.ready;
      const subscription = await registration.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: this.applicationServerKey()
      });
      const response = await this.send("POST",
        this.createUrlValue, {
          ...subscription.toJSON(),
          model: await this.deviceModel()
        }
      );
      /*
        Left subscribed in the browser but unknown to the server, it would
        read as on while nothing could reach it.
      */
      if (!response.ok) {
        await subscription.unsubscribe();
        throw new Error(`the server answered ${response.status}`);
      }
      Turbo.visit(window.location.href, { action: "replace" });
    } catch (error) {
      this.show(`Couldn't turn notifications on: ${error.message}.`);
    }
  }

  async unsubscribe() {
    const subscription = await this.currentSubscription();
    if (subscription) {
      await subscription.unsubscribe();
      await this.send("DELETE", this.deleteUrlValue, { endpoint: subscription.endpoint });
    }
    Turbo.visit(window.location.href, { action: "replace" });
  }

  async currentSubscription() {
    const registration = await navigator.serviceWorker.ready;
    return registration.pushManager.getSubscription();
  }

  /*
    Only Chromium tells, and only on phones and tablets; elsewhere the name is
    what tells devices apart.
  */
  async deviceModel() {
    try {
      const { model } = await navigator.userAgentData.getHighEntropyValues(["model"]);
      return model || null;
    } catch {
      return null;
    }
  }

  async markThisDevice(subscription) {
    if (!subscription || !window.crypto?.subtle) return;

    const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(subscription.endpoint));
    const digest = Array.from(new Uint8Array(bytes), (byte) => byte.toString(16).padStart(2, "0")).join("");
    document.querySelectorAll("[data-this-device]").forEach((badge) => {
      badge.hidden = badge.dataset.thisDevice !== digest;
    });
  }

  refresh(subscription) {
    this.markThisDevice(subscription);
    this.subscribeTarget.hidden = Boolean(subscription);
    this.unsubscribeTarget.hidden = !subscription;
    if (Notification.permission === "denied") {
      this.show("Notifications are blocked for this site. Allow them in the browser's site settings to turn them on.");
      this.subscribeTarget.hidden = true;
    } else {
      this.show(subscription ? "On: this device gets what is ticked for it under Devices." : "Off for this device.");
    }
  }

  show(message) {
    this.statusTarget.textContent = message;
  }

  send(method, url, body) {
    return fetch(url, {
      method,
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
      },
      body: JSON.stringify(body)
    });
  }

  // The key is base64url, and subscribe() takes the raw bytes.
  applicationServerKey() {
    const base64 = this.publicKeyValue.replace(/-/g, "+").replace(/_/g, "/");
    const padded = base64.padEnd(base64.length + (4 - (base64.length % 4)) % 4, "=");
    return Uint8Array.from(atob(padded), (char) => char.charCodeAt(0));
  }
}
