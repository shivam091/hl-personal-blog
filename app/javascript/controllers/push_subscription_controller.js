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

    try {
      await this.refresh(await this.currentSubscription());
    } catch (error) {
      this.show(`Couldn't check this device: ${error.message}. Reload the page to try again.`);
    }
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
    try {
      const subscription = await this.currentSubscription();
      if (subscription) {
        // First, or a refusal would leave the device listed with nothing behind it.
        const response = await this.send("DELETE", this.deleteUrlValue, { endpoint: subscription.endpoint });
        if (!response.ok) throw new Error(`the server answered ${response.status}`);
        await subscription.unsubscribe();
      }
      Turbo.visit(window.location.href, { action: "replace" });
    } catch (error) {
      this.show(`Couldn't turn notifications off: ${error.message}.`);
    }
  }

  async currentSubscription() {
    // Not ready, which never settles when registering failed; registering again is free.
    const registration = await navigator.serviceWorker.register("/service-worker");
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

  // False only when the server is known to have no such device; a browser that can't tell is trusted.
  async markThisDevice(subscription) {
    if (!subscription) return false;
    if (!window.crypto?.subtle) return true;

    const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(subscription.endpoint));
    const digest = Array.from(new Uint8Array(bytes), (byte) => byte.toString(16).padStart(2, "0")).join("");
    const badges = Array.from(document.querySelectorAll("[data-this-device]"));
    badges.forEach((badge) => {
      badge.hidden = badge.dataset.thisDevice !== digest;
    });
    return badges.some((badge) => !badge.hidden);
  }

  /*
    The server drops a device whose push failed or that was removed under
    Devices, and the browser isn't told, so its own subscription isn't enough.
  */
  async refresh(subscription) {
    const on = await this.markThisDevice(subscription);
    this.subscribeTarget.hidden = on;
    this.unsubscribeTarget.hidden = !on;
    if (Notification.permission === "denied") {
      this.show("Notifications are blocked for this site. Allow them in the browser's site settings to turn them on.");
      this.subscribeTarget.hidden = true;
    } else {
      this.show(on ? "On: this device gets what is ticked for it under Devices." : "Off for this device.");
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
