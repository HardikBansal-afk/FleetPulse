// FleetPulse Driver website (for drivers on Android or any phone browser).
// Plain JavaScript, no libraries. Every piece of data is put on the page as text, never as HTML.
(function () {
  "use strict";

  const CONFIG = window.FLEETPULSE_CONFIG || {};
  const SESSION_KEY = "fp.driver.session";
  const isConfigured = CONFIG.projectURL && !String(CONFIG.projectURL).includes("YOUR-")
    && CONFIG.publishableKey && !String(CONFIG.publishableKey).includes("YOUR-");

  const state = {
    session: loadSession(),
    pendingCode: null,
    home: null,
    tab: "trips",
    loadError: null,
    signedOutReason: null,
    busy: false
  };

  // ---------- Small helpers ----------

  /** Builds an element. Children may be strings (added as text), nodes, arrays, null or false. */
  function h(tag, attrs, ...children) {
    const el = document.createElement(tag);
    for (const [key, value] of Object.entries(attrs || {})) {
      if (value === null || value === undefined || value === false) continue;
      if (key.startsWith("on") && typeof value === "function") el.addEventListener(key.slice(2), value);
      else if (key === "class") el.className = value;
      else if (key in el && typeof value !== "string") el[key] = value;
      else el.setAttribute(key, value === true ? "" : value);
    }
    for (const child of children.flat(Infinity)) {
      if (child === null || child === undefined || child === false) continue;
      el.append(child instanceof Node ? child : document.createTextNode(String(child)));
    }
    return el;
  }

  function loadSession() {
    try { return localStorage.getItem(SESSION_KEY); } catch (e) { return null; }
  }
  function saveSession(token) {
    state.session = token;
    try { token ? localStorage.setItem(SESSION_KEY, token) : localStorage.removeItem(SESSION_KEY); } catch (e) { /* private mode: keep in memory */ }
  }

  const inr = (n) => new Intl.NumberFormat("en-IN", { style: "currency", currency: "INR", maximumFractionDigits: 2 }).format(n);
  const km = (n) => new Intl.NumberFormat("en-IN", { maximumFractionDigits: 0 }).format(n) + " km";
  const when = (s) => s ? new Date(s).toLocaleString("en-IN", { day: "numeric", month: "short", hour: "numeric", minute: "2-digit" }) : "";
  const num = (v) => { const n = parseFloat(String(v).replace(/,/g, "")); return Number.isFinite(n) ? n : null; };
  const firstName = (name) => (name || "").split(" ")[0];
  const isIOS = /iPhone|iPad|iPod/.test(navigator.userAgent);
  const deviceLabel = /Android/.test(navigator.userAgent) ? "Android browser" : (isIOS ? "iPhone browser" : "Web browser");

  let toastTimer;
  function toast(text) {
    document.querySelectorAll(".toast").forEach((t) => t.remove());
    document.body.append(h("div", { class: "toast", role: "status" }, "✓ " + text));
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => document.querySelectorAll(".toast").forEach((t) => t.remove()), 2500);
  }

  // ---------- Server ----------

  class SignedOut extends Error {}

  async function rpc(fn, args) {
    const headers = { "Content-Type": "application/json", apikey: CONFIG.publishableKey };
    // New publishable keys go only in "apikey"; a legacy anon key is a JWT and also goes in Authorization.
    if (String(CONFIG.publishableKey).startsWith("eyJ")) headers.Authorization = "Bearer " + CONFIG.publishableKey;
    let res;
    try {
      res = await fetch(CONFIG.projectURL.replace(/\/$/, "") + "/rest/v1/rpc/" + fn, {
        method: "POST", headers, body: JSON.stringify(args), cache: "no-store"
      });
    } catch (e) {
      throw new Error("No signal. Nothing was sent. Try again when you have network.");
    }
    const text = await res.text();
    let data = null;
    try { data = text ? JSON.parse(text) : null; } catch (e) { /* not JSON */ }
    if (!res.ok) {
      const message = (data && data.message) || ("Something went wrong (" + res.status + ").");
      const hint = data && data.hint;
      if (message === "session_invalid") {
        signOutLocal(hint || "You've been signed out. Ask your fleet owner for a new sign-in QR.");
        throw new SignedOut(hint || "Signed out");
      }
      if (message === "invite_invalid") throw new Error(hint || "This QR has expired or was already used.");
      throw new Error(message);
    }
    return data;
  }

  /** Calls a driver function with the session, then refreshes. */
  async function send(fn, args, doneText) {
    await rpc(fn, Object.assign({ p_session: state.session }, args));
    toast(doneText);
    await refresh();
  }

  async function refresh() {
    if (!state.session) return;
    try {
      state.home = await rpc("driver_home", { p_session: state.session });
      state.loadError = null;
    } catch (e) {
      if (!(e instanceof SignedOut)) state.loadError = e.message;
    }
    render();
  }

  async function claim(code) {
    const result = await rpc("driver_claim", { p_invite: code, p_device: deviceLabel });
    saveSession(result.session);
    state.pendingCode = null;
    state.signedOutReason = null;
    await refresh();
  }

  function signOutLocal(reason) {
    saveSession(null);
    state.home = null;
    state.signedOutReason = reason || null;
    closeSheet();
    render();
  }

  // ---------- Data ----------

  const trips = () => (state.home && state.home.trips) || [];
  const vehicles = () => (state.home && state.home.vehicles) || [];
  const vehicleById = (id) => vehicles().find((v) => v.id === id) || null;
  const currentTrip = () => trips().find((t) => t.status === "ongoing") || trips().find((t) => t.status === "booked") || null;
  const openTrips = () => trips().filter((t) => t.status !== "completed");

  // ---------- Screens ----------

  function render() {
    const app = document.getElementById("app");
    app.replaceChildren();
    if (!isConfigured) {
      app.append(h("div", { class: "screen hero" },
        h("div", { class: "badge" }, "⚙︎"),
        h("h1", {}, "Not connected yet"),
        h("p", {}, "Add the Supabase Project URL and publishable key in config.js.")));
      return;
    }
    if (state.pendingCode) return app.append(joinScreen());
    if (!state.session) return app.append(signedOutScreen());

    const d = state.home && state.home.driver;
    app.append(h("header", { class: "top" },
      h("h1", {}, ({ trips: d ? "Hi, " + firstName(d.name) : "My Trips", send: "Send", history: "History", me: "Me" })[state.tab]),
      d && d.company ? h("p", {}, d.company) : null));

    const screen = h("main", { class: "screen" });
    if (state.loadError && !state.home) screen.append(h("div", { class: "error" }, state.loadError));
    if (!state.home && !state.loadError) screen.append(h("p", { class: "empty" }, "Loading your trips…"));
    if (state.home) {
      ({ trips: tripsScreen, send: sendScreen, history: historyScreen, me: meScreen })[state.tab](screen);
    }
    app.append(screen, tabs());
  }

  function tabs() {
    const item = (id, icon, label) => h("button", {
      "aria-current": state.tab === id ? "page" : null,
      onclick: () => { state.tab = id; render(); window.scrollTo(0, 0); }
    }, h("span", { class: "i", "aria-hidden": "true" }, icon), label);
    return h("nav", { class: "tabs" },
      item("trips", "🛣️", "Trips"), item("send", "➕", "Send"), item("history", "🕘", "History"), item("me", "👤", "Me"));
  }

  function joinScreen() {
    const error = h("div", { class: "error", hidden: true });
    const go = h("button", {
      class: "btn", onclick: async () => {
        go.disabled = true; go.textContent = "Signing in…"; error.hidden = true;
        try { await claim(state.pendingCode); } catch (e) {
          error.textContent = e.message; error.hidden = false; go.disabled = false; go.textContent = "Continue in this browser";
        }
      }
    }, "Continue in this browser");
    return h("div", { class: "screen hero" },
      h("div", { class: "badge", "aria-hidden": "true" }, "🚚"),
      h("h1", {}, "FleetPulse Driver"),
      h("p", {}, "Your fleet owner invited you. Sign in to see your trips and send fuel, bills and checks."),
      go,
      isIOS ? h("a", { class: "btn secondary", href: (CONFIG.iosAppScheme || "fleetpulsedriver") + "://join?code=" + encodeURIComponent(state.pendingCode) },
        "Open in the iPhone app") : null,
      isIOS ? h("p", { class: "sub" }, "Have the FleetPulse Driver app? Open it there instead. The QR works only once.") : null,
      error);
  }

  function signedOutScreen() {
    return h("div", { class: "screen hero" },
      h("div", { class: "badge", "aria-hidden": "true" }, "🚚"),
      h("h1", {}, "FleetPulse Driver"),
      state.signedOutReason ? h("div", { class: "error" }, state.signedOutReason) : null,
      h("p", {}, "To sign in, ask your fleet owner to open your profile in FleetPulse and tap Show Sign-in QR. Scan it with your phone camera or Google Lens."));
  }

  // Trips
  function tripsScreen(screen) {
    const trip = currentTrip();
    if (trip) {
      screen.append(h("h2", {}, trip.status === "ongoing" ? "On the way" : "Next trip"), tripCard(trip));
      screen.append(h("h2", {}, "Quick send"), h("div", { class: "quick" },
        quickButton("⛽", "Fuel", "fuel"), quickButton("🧾", "Bill", "bill"),
        quickButton("✅", "Check", "inspection"), quickButton("⚠️", "Problem", "problem")));
    } else {
      screen.append(h("div", { class: "empty" }, h("b", {}, "No trips right now"), h("p", {}, "When your owner books you on a trip, it shows up here.")));
    }
    const upcoming = openTrips().filter((t) => !trip || t.id !== trip.id);
    if (upcoming.length) screen.append(h("h2", {}, "Upcoming"), h("div", {}, upcoming.map(tripCard)));
    const done = trips().filter((t) => t.status === "completed");
    if (done.length) {
      screen.append(h("h2", {}, "Completed (last 14 days)"), h("div", { class: "list" }, done.map((t) =>
        h("div", { class: "row" }, h("div", { class: "grow" },
          h("div", { class: "title" }, t.origin + " → " + t.destination),
          h("div", { class: "sub" }, [t.trip_code, when(t.completed_at), t.vehicle_registration].filter(Boolean).join(" · ")))))));
    }
  }

  function quickButton(icon, label, form) {
    return h("button", { onclick: () => openForm(form) }, h("span", { class: "i", "aria-hidden": "true" }, icon), label);
  }

  function tripCard(trip) {
    const v = vehicleById(trip.vehicle_id);
    const status = { ongoing: ["On the way", "good"], completed: ["Completed", "muted"] }[trip.status] || ["Booked", "caution"];
    const crew = (trip.co_drivers || []).map((n) => n + " (co-driver)").concat(trip.helper_name ? [trip.helper_name + " (helper)"] : []);
    return h("div", { class: "card" },
      h("div", { class: "spread" }, h("span", { class: "pill " + status[1] }, status[0]), h("span", { class: "sub" }, trip.trip_code)),
      h("div", { class: "route" },
        h("div", {}, h("small", {}, "FROM"), h("b", {}, trip.origin)),
        h("div", { class: "arrow", "aria-hidden": "true" }, "→"),
        h("div", {}, h("small", {}, "TO"), h("b", {}, trip.destination))),
      h("div", { class: "meta" }, h("span", {}, "↔ " + km(trip.distance_km)), trip.start_date ? h("span", {}, "📅 " + when(trip.start_date)) : null),
      v && v.on_hold ? h("div", { class: "hold", role: "alert" }, h("b", {}, "⛔ DO NOT DRIVE " + v.registration),
        v.hold_reason || "This vehicle is on a safety hold. Call your fleet owner.") : null,
      h("div", {}, "🚚 " + (v ? v.registration + (v.make_model ? " · " + v.make_model : "") : (trip.vehicle_registration || "Vehicle not assigned yet"))),
      crew.length ? h("div", { class: "sub" }, "👥 " + crew.join(", ")) : null,
      trip.notes && trip.notes.trim() ? h("div", { class: "notes" }, h("div", { class: "sub" }, "Instructions"), trip.notes) : null,
      trip.start_odometer != null ? h("div", { class: "sub" }, "Started at " + km(trip.start_odometer) + (trip.end_odometer != null ? ", finished at " + km(trip.end_odometer) : "")) : null,
      trip.status === "booked" ? h("button", {
        class: "btn", disabled: !trip.vehicle_id || (v && v.on_hold), onclick: () => openOdometer("start", trip, v)
      }, "▶ Start Trip") : null,
      trip.status === "ongoing" ? h("button", { class: "btn", onclick: () => openOdometer("complete", trip, v) }, "🏁 Complete Trip") : null);
  }

  // Send
  const FORMS = {
    fuel: { icon: "⛽", title: "Log Fuel", sub: "Litres or kg, amount and the receipt" },
    bill: { icon: "🧾", title: "Upload Bill", sub: "Toll, loading, repairs, allowance…" },
    inspection: { icon: "✅", title: "Daily Inspection", sub: "Brakes, tyres, lights and more" },
    problem: { icon: "⚠️", title: "Report a Problem", sub: "Something wrong with the vehicle" },
    odometer: { icon: "🔢", title: "Update Odometer", sub: "Current km reading" }
  };

  function sendScreen(screen) {
    if (!vehicles().length) screen.append(h("p", { class: "hint" }, "You can send updates once you're on a trip with a vehicle."));
    screen.append(h("div", { class: "list" }, Object.entries(FORMS).map(([id, f]) =>
      h("button", { class: "row", disabled: id === "bill" ? !trips().length : !vehicles().length, onclick: () => openForm(id) },
        h("span", { class: "icon" + (id === "problem" ? " warn" : ""), "aria-hidden": "true" }, f.icon),
        h("span", { class: "grow" }, h("div", { class: "title" }, f.title), h("div", { class: "sub" }, f.sub))))));
    screen.append(h("p", { class: "hint gap" },
      "Everything you send goes to " + ((state.home.driver && state.home.driver.company) || "your fleet owner") + ". Bills wait for their approval."));
  }

  // History
  const KIND = {
    trip_start: ["▶", "Trip started"], trip_complete: ["🏁", "Trip completed"], fuel: ["⛽", "Fuel"],
    expense: ["🧾", "Bill"], inspection: ["✅", "Inspection"], fault: ["⚠️", "Problem reported"], odometer: ["🔢", "Odometer"]
  };
  function historyScreen(screen) {
    const items = state.home.history || [];
    if (!items.length) return screen.append(h("div", { class: "empty" }, h("b", {}, "Nothing sent yet"), h("p", {}, "Fuel, bills and checks you send appear here.")));
    screen.append(h("div", { class: "list" }, items.map((item) => {
      const p = item.payload || {};
      const [icon, title] = KIND[item.kind] || ["•", "Update"];
      let detail = "";
      if (item.kind === "fuel") detail = [p.quantity != null ? p.quantity + " " + (p.unit || "") : "", p.amount != null ? inr(p.amount) : ""].filter(Boolean).join(" · ");
      else if (item.kind === "expense") detail = [BILLS[p.category] || "", p.amount != null ? inr(p.amount) : ""].filter(Boolean).join(" · ");
      else if (item.kind === "fault") detail = p.description || "";
      else if (p.odometer != null) detail = km(p.odometer);
      return h("div", { class: "row" },
        h("span", { class: "icon" + (item.kind === "fault" ? " warn" : ""), "aria-hidden": "true" }, icon),
        h("div", { class: "grow" }, h("div", { class: "title" }, title), h("div", { class: "sub" }, [detail, when(item.created_at)].filter(Boolean).join(" · "))),
        item.received ? h("span", { class: "tick", title: "Received by owner" }, "✓✓") : h("span", { class: "sub", title: "Sent" }, "✓"));
    })));
    screen.append(h("p", { class: "hint gap" }, "✓ sent · ✓✓ received by your owner's app"));
  }

  // Me
  function meScreen(screen) {
    const d = state.home.driver || {};
    screen.append(h("div", { class: "list" },
      h("div", { class: "row" }, h("span", { class: "grow" }, "Name"), h("b", {}, d.name || "")),
      d.phone ? h("div", { class: "row" }, h("span", { class: "grow" }, "Phone"), h("b", {}, d.phone)) : null,
      d.company ? h("div", { class: "row" }, h("span", { class: "grow" }, "Fleet"), h("b", {}, d.company)) : null));
    screen.append(h("button", { class: "btn secondary", onclick: () => refresh().then(() => { if (state.session) toast("Updated"); }) }, "Refresh"));
    screen.append(h("button", {
      class: "btn danger", onclick: async () => {
        if (!confirm("Sign out of FleetPulse Driver? You'll need a new QR from your owner to sign in again.")) return;
        try { await rpc("driver_sign_out", { p_session: state.session }); } catch (e) { /* signed out locally anyway */ }
        signOutLocal(null);
      }
    }, "Sign Out"));
  }

  // ---------- Bottom-sheet forms ----------

  function closeSheet() { document.querySelectorAll(".sheet-bg").forEach((s) => s.remove()); }

  /** Shows a sheet. `build` fills the body and returns a function that sends (or throws a message). */
  function sheet(title, build) {
    closeSheet();
    const body = h("div");
    const error = h("div", { class: "error", hidden: true });
    const sendButton = h("button", { class: "link strong" }, "Send");
    const submit = build(body);
    sendButton.addEventListener("click", async () => {
      error.hidden = true;
      sendButton.disabled = true; sendButton.textContent = "Sending…";
      try { await submit(); closeSheet(); } catch (e) {
        if (e instanceof SignedOut) return;
        error.textContent = e.message; error.hidden = false;
        sendButton.disabled = false; sendButton.textContent = "Send";
      }
    });
    const bg = h("div", { class: "sheet-bg", onclick: (e) => { if (e.target === bg) closeSheet(); } },
      h("div", { class: "sheet", role: "dialog", "aria-modal": "true", "aria-label": title },
        h("header", {}, h("button", { class: "link", onclick: closeSheet }, "Cancel"), h("b", {}, title), sendButton),
        body, error));
    document.body.append(bg);
  }

  function field(label, input) { return h("label", { class: "field" }, h("span", {}, label), input); }
  function numberInput(placeholder, decimal) {
    return h("input", { type: "text", inputmode: decimal ? "decimal" : "numeric", autocomplete: "off", placeholder: placeholder || "" });
  }
  function select(options, selected) {
    return h("select", {}, options.map(([value, label]) => h("option", { value, selected: value === selected }, label)));
  }
  function vehicleSelect() {
    const preferred = currentTrip() && currentTrip().vehicle_id;
    return select(vehicles().map((v) => [v.id, v.registration + (v.on_hold ? " ⛔" : "")]), preferred);
  }
  function need(value, message) { if (value === null || value === undefined || value === "") throw new Error(message); return value; }

  /** A photo picker that shrinks the picture to about 1280 px JPEG before sending. */
  function photoInput() {
    let base64 = null;
    const preview = h("img", { class: "preview", alt: "Photo preview", hidden: true });
    const input = h("input", { type: "file", accept: "image/*" });
    const status = h("div", { class: "sub" });
    input.addEventListener("change", async () => {
      base64 = null; preview.hidden = true;
      const file = input.files && input.files[0];
      if (!file) return;
      status.textContent = "Preparing photo…";
      try {
        const dataURL = await shrink(file);
        base64 = dataURL.split(",")[1];
        preview.src = dataURL; preview.hidden = false;
        status.textContent = "Ready (" + Math.round(base64.length * 0.75 / 1024) + " KB)";
      } catch (e) {
        status.textContent = "Couldn't read that photo. Try another.";
      }
    });
    const el = h("label", { class: "field" }, h("span", {}, "Receipt photo (camera or gallery)"), input, status, preview);
    return { el, value: () => base64 };
  }

  async function shrink(file, max = 1280, quality = 0.6) {
    const bitmap = await (window.createImageBitmap
      ? createImageBitmap(file, { imageOrientation: "from-image" })
      : new Promise((resolve, reject) => {
          const img = new Image();
          img.onload = () => resolve(img); img.onerror = reject;
          img.src = URL.createObjectURL(file);
        }));
    const scale = Math.min(1, max / Math.max(bitmap.width, bitmap.height));
    const canvas = document.createElement("canvas");
    canvas.width = Math.round(bitmap.width * scale);
    canvas.height = Math.round(bitmap.height * scale);
    canvas.getContext("2d").drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    return canvas.toDataURL("image/jpeg", quality);
  }

  function openOdometer(kind, trip, vehicle) {
    sheet(kind === "start" ? "Start Trip" : "Complete Trip", (body) => {
      const odo = numberInput("Odometer (km)");
      const last = trip.start_odometer != null ? trip.start_odometer : (vehicle && vehicle.odometer_km);
      body.append(field(kind === "start" ? "Odometer now, before you leave" : "Odometer now, at the destination", odo),
        last != null ? h("p", { class: "hint" }, "Last reading: " + km(last)) : null);
      setTimeout(() => odo.focus(), 50);
      return () => send(kind === "start" ? "driver_start_trip" : "driver_complete_trip",
        { p_trip: trip.id, p_odometer: need(num(odo.value), "Enter the odometer reading.") },
        kind === "start" ? "Trip started. Drive safe!" : "Trip completed");
    });
  }

  const BILLS = { fuel: "Fuel", toll: "Toll", driverAllowance: "Driver Allowance", loadingUnloading: "Loading / Unloading", enRouteRepair: "En-route Repair", other: "Other" };
  const PARTS = { brakes: "Brakes", steering: "Steering", tyres: "Tyres", fluidLeakage: "Fluid Leakage", lights: "Lights", mirrors: "Mirrors", horn: "Horn" };
  const AREAS = { brakes: "Brakes", steering: "Steering", tyres: "Tyres", engine: "Engine", transmission: "Gearbox / Clutch", electrical: "Electrical", suspension: "Suspension", fluidLeak: "Fluid Leak", lights: "Lights", body: "Body / Fittings", other: "Other" };

  function openForm(kind) {
    if (kind === "fuel") return sheet("Log Fuel", (body) => {
      const vehicle = vehicleSelect(), odo = numberInput(), qty = numberInput("", true), amount = numberInput("", true);
      const full = h("input", { type: "checkbox", checked: true });
      const photo = photoInput();
      const unit = () => (vehicleById(vehicle.value) || {}).fuel_unit || "L";
      const qtyField = field("Quantity (" + unit() + ")", qty);
      vehicle.addEventListener("change", () => { qtyField.firstChild.textContent = "Quantity (" + unit() + ")"; });
      body.append(field("Vehicle", vehicle), field("Odometer (km)", odo), qtyField, field("Amount (₹)", amount),
        h("label", { class: "check" }, full, "Filled the tank full"), photo.el);
      return () => {
        const trip = openTrips().find((t) => t.vehicle_id === vehicle.value);
        return send("driver_log_fuel", {
          p_vehicle: need(vehicle.value, "Choose a vehicle."),
          p_trip: trip ? trip.id : null,
          p_odometer: need(num(odo.value), "Enter the odometer reading."),
          p_quantity: need(num(qty.value), "Enter the fuel quantity."),
          p_amount: need(num(amount.value), "Enter the amount."),
          p_full_tank: full.checked,
          p_photo: photo.value()
        }, "Fuel sent");
      };
    });

    if (kind === "bill") return sheet("Upload Bill", (body) => {
      const current = currentTrip();
      const trip = select(trips().map((t) => [t.id, t.trip_code + " · " + t.destination]), current && current.id);
      const category = select(Object.entries(BILLS), "toll");
      const amount = numberInput("", true);
      const notes = h("textarea", { rows: 2, maxlength: 500, placeholder: "Note (needed for Other)" });
      const photo = photoInput();
      body.append(field("Trip", trip), field("Category", category), field("Amount (₹)", amount), field("Note", notes),
        h("p", { class: "hint" }, "Your owner approves each bill. For fuel with litres and odometer, use Log Fuel."), photo.el);
      return () => send("driver_log_expense", {
        p_trip: need(trip.value, "Choose a trip."), p_category: category.value,
        p_amount: need(num(amount.value), "Enter the amount."), p_notes: notes.value.trim(), p_photo: photo.value()
      }, "Bill sent for approval");
    });

    if (kind === "inspection") return sheet("Daily Inspection", (body) => {
      const vehicle = vehicleSelect(), odo = numberInput("Optional");
      const rows = Object.entries(PARTS).map(([id, label]) => {
        const answer = select([["", "Not checked"], ["passed", "OK"], ["minor", "Minor"], ["moderate", "Moderate"], ["serious", "Serious"]], "");
        const note = h("input", { type: "text", placeholder: "What did you see?", maxlength: 300, hidden: true });
        answer.addEventListener("change", () => { note.hidden = !answer.value || answer.value === "passed"; });
        body.append(h("div", { class: "inspect" }, h("div", { class: "spread" }, h("b", {}, label), answer), note));
        return { id, answer, note };
      });
      body.prepend(field("Vehicle", vehicle), field("Odometer", odo));
      body.append(h("button", { class: "btn secondary", onclick: () => rows.forEach((r) => { if (!r.answer.value) r.answer.value = "passed"; }) }, "Mark the rest OK"),
        h("p", { class: "hint gap" }, "Only mark what you actually checked. A serious problem with brakes, steering or tyres stops the vehicle until it is repaired."));
      return () => {
        const items = rows.filter((r) => r.answer.value).map((r) => ({ component: r.id, result: r.answer.value, note: r.note.value.trim() }));
        if (!items.length) throw new Error("Check at least one item.");
        return send("driver_submit_inspection", {
          p_vehicle: need(vehicle.value, "Choose a vehicle."), p_odometer: num(odo.value), p_items: items
        }, "Inspection sent");
      };
    });

    if (kind === "problem") return sheet("Report a Problem", (body) => {
      const vehicle = vehicleSelect();
      const area = select(Object.entries(AREAS), "engine");
      const severity = select([["minor", "Minor"], ["moderate", "Moderate"], ["critical", "Critical: unsafe to drive"]], "moderate");
      const details = h("textarea", { rows: 3, maxlength: 500, placeholder: "What's wrong?" });
      const hint = h("p", { class: "hint" }, "Your owner sees this straight away.");
      severity.addEventListener("change", () => {
        hint.textContent = severity.value === "critical" ? "Critical stops the vehicle until your owner clears it." : "Your owner sees this straight away.";
      });
      body.append(field("Vehicle", vehicle), field("Problem with", area), field("How serious", severity), field("Details", details), hint);
      return () => send("driver_report_fault", {
        p_vehicle: need(vehicle.value, "Choose a vehicle."), p_category: area.value, p_severity: severity.value,
        p_description: need(details.value.trim(), "Describe the problem.")
      }, severity.value === "critical" ? "Reported. Don't drive this vehicle." : "Problem reported");
    });

    if (kind === "odometer") return sheet("Update Odometer", (body) => {
      const vehicle = vehicleSelect(), odo = numberInput();
      const hint = h("p", { class: "hint" });
      const showLast = () => { const v = vehicleById(vehicle.value); hint.textContent = v ? "Last reading: " + km(v.odometer_km) : ""; };
      vehicle.addEventListener("change", showLast); showLast();
      body.append(field("Vehicle", vehicle), field("Odometer (km)", odo), hint);
      return () => send("driver_update_odometer", {
        p_vehicle: need(vehicle.value, "Choose a vehicle."), p_odometer: need(num(odo.value), "Enter the odometer reading.")
      }, "Odometer updated");
    });
  }

  // ---------- Start ----------

  function readInviteFromURL() {
    const match = /(?:^|[#&?])join=([0-9a-fA-F]{64})/.exec(location.hash + "&" + location.search);
    if (match) {
      state.pendingCode = match[1].toLowerCase();
      // Remove the code from the address bar so it isn't left in history or screenshots.
      history.replaceState(null, "", location.pathname);
    }
  }

  readInviteFromURL();
  render();
  refresh();
  setInterval(() => { if (document.visibilityState === "visible" && state.session && !state.pendingCode) refresh(); }, 60000);
  // A new invite link tapped while this page is already open only changes the "#" part.
  window.addEventListener("hashchange", () => { readInviteFromURL(); render(); });
  document.addEventListener("visibilitychange", () => { if (document.visibilityState === "visible" && state.session) refresh(); });
})();
