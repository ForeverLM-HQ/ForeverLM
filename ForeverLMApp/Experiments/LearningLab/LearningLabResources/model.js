function simulate(delay, feedback) {
  const trace = [{ t: 0, temp: 18, on: true }],
    dt = 0.25;
  for (let step = 1; step <= 360; step++) {
    const last = trace[step - 1],
      sensor = trace[Math.max(0, step - 1 - Math.round(delay / dt))].temp;
    const on = feedback ? sensor < 20 : true;
    const temp = last.temp + dt * ((on ? 1.25 : 0) - 0.08 * (last.temp - 12));
    trace.push({ t: step * dt, temp, on });
  }
  return trace;
}
function observations(text) {
  if (!text.trim()) return [];
  const points = [];
  for (const line of text.trim().split("\n")) {
    const cells = line
      .trim()
      .split(",")
      .map((x) => x.trim());
    if (
      cells.length !== 2 ||
      !cells[0] ||
      !cells[1] ||
      !cells.every((x) => Number.isFinite(Number(x)))
    )
      throw Error("Enter one minute, temperature pair per line.");
    const [t, temp] = cells.map(Number);
    if (t < 0 || t > 90 || (points.length && t <= points.at(-1).t))
      throw Error(
        "Observation times must increase and fall between 0 and 90 minutes.",
      );
    points.push({ t, temp });
  }
  return points;
}
function temperatureChart(original, changed, measured, index) {
  const shown = original[index].t;
  const values = [12, 28, ...measured.map((p) => p.temp)];
  const lo = Math.floor(Math.min(...values)),
    hi = Math.ceil(Math.max(...values));
  const x = (t) => 48 + (t / 90) * 625,
    y = (v) => 187 - ((v - lo) / (hi - lo)) * 154;
  const line = (series, color, dash) =>
    `<polyline fill="none" stroke="${color}" stroke-width="2.6" stroke-dasharray="${dash}" points="${series.map((p) => `${x(p.t).toFixed(1)},${y(p.temp).toFixed(1)}`).join(" ")}"/>`;
  const ticks = [lo, (lo + hi) / 2, hi];
  return `<svg class="chart" viewBox="0 0 700 225" role="img" aria-label="Temperature over time for the immediate thermostat and the changed model"><g fill="var(--muted)" font-size="12"><text x="8" y="18">Temperature (°C)</text>${ticks.map((v) => `<text x="12" y="${y(v) + 4}">${v}</text><line x1="47" x2="674" y1="${y(v)}" y2="${y(v)}" stroke="var(--line)"/>`).join("")}${[0, 30, 60, 90].map((t) => `<text x="${x(t)}" y="212" text-anchor="middle">${t} min</text>`).join("")}<line x1="48" x2="673" y1="${y(20)}" y2="${y(20)}" stroke="var(--muted)" stroke-dasharray="2 6"/></g>${line(original.slice(0, index + 1), "var(--accent)", "")}${line(changed.slice(0, index + 1), "var(--warm)", "6 4")}${measured
    .filter((p) => p.t <= shown)
    .map(
      (p) =>
        `<circle cx="${x(p.t)}" cy="${y(p.temp)}" r="3.5" fill="var(--ink)"><title>${p.t} min, ${p.temp} °C measured</title></circle>`,
    )
    .join("")}</svg>`;
}
let timerModel = null;
const model = {
  initial: () => ({
    delay: 4,
    feedback: true,
    prediction: "",
    reflection: "",
    ran: false,
    frame: 0,
    ref: null,
    measured: "",
    points: [],
  }),
  view() {
    const s = data();
    return `<p class="lead">Change when a thermostat senses the room. Predict how the temperature will respond.</p><div class="box"><div class="row"><h3>Thermostat feedback</h3>${libraryButton("Attach source evidence", "evidence")}</div>${s.ref ? citation(s.ref) : ""}
        <div class="pair"><label class="field">Sensor delay · <output id="delay-value">${s.delay} min</output><input type="range" id="delay" min="0" max="12" step="0.5" value="${s.delay}"></label><label class="field">Heater rule<select id="rule"><option value="on" ${s.feedback ? "selected" : ""}>Switch at 20 °C</option><option value="off" ${!s.feedback ? "selected" : ""}>Leave heater on</option></select></label></div>
        ${field("How will this trace differ from an immediate thermostat?", "prediction")}<div class="buttons">${btn("Run comparison", "run", true)}</div>
        <div class="legend"><span>Immediate thermostat</span><span class="varied">Changed model</span>${s.points.length ? `<span class="observed">Source measurements</span>` : ""}</div><div id="thermo-chart"></div>
        ${s.ran ? `<label class="field">Time · <output id="time-value"></output><input id="frame" type="range" min="0" max="360" value="${s.frame}" aria-label="Simulation time"></label><div class="row"><div class="buttons">${btn("Play", "play")}${btn("Step", "step")}</div><div id="thermo-readout" class="minor"></div></div>${field("Which feature did the delay or heater rule explain?", "reflection")}` : ""}
        <details><summary>Model assumptions</summary><p>One room starts at 18 °C. Outside stays at 12 °C. Heating adds 1.25 °C per minute. Each minute the room loses 8% of the inside–outside temperature difference. Both runs use quarter-minute steps and differ only in the controls above.</p></details>
        ${s.ref ? `<details><summary>Add measured temperatures from this source</summary>${field("Minutes, °C — one observed pair per line", "measured", { placeholder: "0, 18.0" })}${btn("Apply measurements", "measure")}</details>` : ""}</div>`;
  },
  attach(s, slot, ref) {
    Object.assign(s, { ref, points: [], measured: "" });
  },
  stop() {
    if (timerModel !== null) clearInterval(timerModel);
    timerModel = null;
  },
  mount() {
    this.stop();
    this.paint();
  },
  paint() {
    const s = data(),
      a = simulate(0, true),
      b = simulate(s.delay, s.feedback),
      i = s.ran ? s.frame : 0;
    $("#thermo-chart").innerHTML = temperatureChart(a, b, s.points, i);
    if (s.ran) {
      $("#time-value").textContent = `${a[i].t} min`;
      $("#frame").value = i;
      $("#thermo-readout").textContent =
        `Immediate ${a[i].temp.toFixed(1)} °C · Changed ${b[i].temp.toFixed(1)} °C · Heater ${b[i].on ? "on" : "off"}`;
    }
  },
  input(el) {
    if (el.id === "frame") {
      this.stop();
      data().frame = Number(el.value);
      this.paint();
      void persist();
    }
    if (el.id === "delay" || el.id === "rule") {
      this.stop();
      const s = data();
      s.delay = Number($("#delay").value);
      s.feedback = $("#rule").value === "on";
      $("#delay-value").textContent = `${s.delay} min`;
      const wasRun = s.ran;
      s.ran = false;
      s.frame = 0;
      if (wasRun) show();
      else this.paint();
      void persist();
    }
  },
  act(act) {
    const s = data();
    if (act === "measure") {
      try {
        const points = observations(s.measured);
        change((v) => {
          v.points = points;
        });
      } catch (e) {
        notify(e.message, true);
      }
      return;
    }
    if (act === "run" && !s.prediction.trim()) {
      notify("Enter a prediction before running both models.");
      return;
    }
    if (act === "run") {
      change((v) => {
        v.ran = true;
        v.frame = 360;
      });
      return;
    }
    if (act === "step") {
      this.stop();
      s.frame = s.frame >= 360 ? 0 : Math.min(360, s.frame + 4);
      this.paint();
      void persist();
      return;
    }
    if (act === "play") {
      if (timerModel !== null) {
        this.stop();
        show();
        void persist();
        return;
      }
      if (s.frame === 360) s.frame = 0;
      $("#exercise [data-act=play]").textContent = "Pause";
      timerModel = setInterval(() => {
        if (active !== "model") {
          this.stop();
          return;
        }
        s.frame = Math.min(360, s.frame + 4);
        this.paint();
        if (s.frame === 360) {
          this.stop();
          show();
          void persist();
        }
      }, 100);
    }
  },
};
