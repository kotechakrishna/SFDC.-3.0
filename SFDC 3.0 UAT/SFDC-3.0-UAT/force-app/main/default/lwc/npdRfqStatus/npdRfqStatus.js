import { LightningElement, api } from "lwc";
import { notifyRecordUpdateAvailable } from "lightning/uiRecordApi";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getRfqStatus from "@salesforce/apex/NpdRfqStatusController.getRfqStatus";
import syncFromSap from "@salesforce/apex/NpdRfqStatusController.syncFromSap";

const TRACK_CLASS = "track track_stages";

const BLANK_DATES = ["", "0000-00-00", "00000000"];
const MONTHS = [
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "May",
  "Jun",
  "Jul",
  "Aug",
  "Sep",
  "Oct",
  "Nov",
  "Dec"
];

// ---------------------------------------------------------------- feasibility documents (7 SAP work steps)

const STEPS = [
  {
    key: "FEAS",
    label: "Feasibility",
    statusField: "FEASB_STATUS",
    dateField: "FEAS_DATE"
  },
  {
    key: "DECO",
    label: "Decoration",
    statusField: "DECO_STATUS",
    dateField: "DECO_DATE"
  },
  {
    key: "DRW",
    label: "Drawing",
    statusField: "DRW_STATUS",
    dateField: "DRW_DATE"
  },
  {
    key: "PACK",
    label: "Packing",
    statusField: "PACK_STATUS",
    dateField: "PACK_DATE"
  },
  {
    key: "PACK_FEAS",
    label: "Packing Feasibility",
    statusField: "PACK_FEAS_STAT",
    dateField: "PACK_FEAS_DATE"
  },
  {
    key: "COST",
    label: "Costing",
    statusField: "COST_STATUS",
    dateField: "COST_DATE"
  },
  {
    key: "DECO_COST",
    label: "Decoration Costing",
    statusField: "DECO_COST_STATUS",
    dateField: null
  }
];

// SAP sends free status text. Only the marker style is derived from it;
// the text itself is always shown exactly as SAP sent it.
const REJECTED_PATTERN =
  /(not\s*feasible|infeasible|not\s*approved|reject|dropped|cancel|not\s*ok|fail)/i;
const NOT_NEEDED_PATTERN = /(not\s*required|not\s*applicable|^n\/?a$)/i;
const DONE_PATTERN =
  /(complete|approved|feasible|done|finish|released|accepted|closed|costed|\bok\b)/i;

const STATE_LABELS = {
  done: "Done",
  progress: "In progress",
  rejected: "Rejected",
  notneeded: "Not needed",
  notstarted: "Not started"
};

// ---------------------------------------------------------------- SAP stage pipeline (STAGES)
// EFFECTIVE_STATUS comes from Apex (NpdSapStageService): a stage before a COMPLETED stage counts as Completed.
const STAGE_STATES = {
  Completed: { key: "done", label: "Completed" },
  "In Progress": { key: "progress", label: "In progress" },
  "Not Started": { key: "notstarted", label: "Not started" }
};

function str(value) {
  return value === null || value === undefined ? "" : String(value).trim();
}

function isChecked(value) {
  const u = str(value).toUpperCase();
  return u === "X" || u === "Y";
}

function yesNo(value) {
  return isChecked(value) ? "Yes" : "No";
}

function titleCase(value) {
  return str(value)
    .toLowerCase()
    .replace(/\b\w/g, (c) => c.toUpperCase());
}

function parseSapDate(value) {
  const v = str(value);
  if (BLANK_DATES.includes(v)) {
    return null;
  }
  return /^(\d{4})-?(\d{2})-?(\d{2})$/.exec(v);
}

function formatDate(value) {
  const m = parseSapDate(value);
  if (!m) {
    return BLANK_DATES.includes(str(value)) ? "" : str(value);
  }
  const month = MONTHS[Number(m[2]) - 1];
  return month ? m[3] + " " + month + " " + m[1] : str(value);
}

// ---------------------------------------------------------------- feasibility documents

function statusState(text) {
  if (!text) {
    return "notstarted";
  }
  if (REJECTED_PATTERN.test(text)) {
    return "rejected";
  }
  if (NOT_NEEDED_PATTERN.test(text)) {
    return "notneeded";
  }
  if (DONE_PATTERN.test(text)) {
    return "done";
  }
  return "progress";
}

function buildStep(f, s) {
  const text = str(f[s.statusField]);
  const state = statusState(text);
  return {
    key: s.key,
    state,
    label: s.label,
    statusText: text || STATE_LABELS.notstarted,
    date: s.dateField ? formatDate(f[s.dateField]) : "",
    stateLabel: STATE_LABELS[state],
    stepClass: "step step_" + state
  };
}

function progressText(steps) {
  const count = (state) => steps.filter((s) => s.state === state).length;
  const total = steps.length - count("notneeded");
  const rejected = count("rejected");
  let text = count("done") + " of " + total + " done";
  if (rejected) {
    text += " · " + rejected + " rejected";
  }
  return text;
}

function buildFeasibility(f, index) {
  const steps = STEPS.map((s) => buildStep(f, s));
  const no = str(f.FEASB);
  return {
    key: (no || "feas") + "-" + index,
    title: no ? "Feasibility " + no : "Feasibility",
    progress: progressText(steps),
    steps
  };
}

// ---------------------------------------------------------------- SAP stage pipeline

// Tile: marker, name, status, one date (like the feasibility steps). Hover/focus card: every SAP value of the stage.
function buildStageRow(s, index, feasb) {
  const state = STAGE_STATES[str(s.EFFECTIVE_STATUS)] || STAGE_STATES["Not Started"];
  const done = state === STAGE_STATES.Completed;
  const started = formatDate(s.ACT_START);
  let date = "";
  if (done) {
    date = formatDate(s.ACT_END);
  } else if (state === STAGE_STATES["In Progress"] && started) {
    date = "Since " + started;
  }
  const leadTime = Number(str(s.LEAD_TIME)) > 0 ? str(s.LEAD_TIME) : "";
  const facts = [
    ["Planned start", formatDate(s.PLAN_START)],
    ["Planned end", formatDate(s.PLAN_END)],
    ["Actual start", started],
    ["Actual end", formatDate(s.ACT_END)],
    ["SAP status", titleCase(s.STATUS)],
    ["Sample no.", str(s.SAM_NUM), true],
    ["Lead time", leadTime, true]
  ]
    .filter(([, value, optional]) => value || !optional)
    .map(([label, value]) => ({ key: label, label, value: value || "—" }));
  return {
    key: (feasb || "feas") + "-" + str(s.STAGE_SEQ) + "-" + index,
    seq: str(s.STAGE_SEQ),
    label: titleCase(s.STAGE_NAME) || "—",
    done,
    stepClass: "step step_" + state.key,
    stepStyle: "--i: " + index,
    statusLabel: state.label,
    cardStatusClass: "card-status card-status_" + state.key,
    date,
    facts,
    note:
      done && str(s.STATUS).toUpperCase() !== "COMPLETED"
        ? "Counted as completed: a later stage is already closed in SAP."
        : ""
  };
}

// One horizontal pipeline per feasibility, stages sorted by STAGE_SEQ; the current stage is the first one not completed
function buildStagePlans(r) {
  const items = r.STAGES && Array.isArray(r.STAGES.item) ? r.STAGES.item : [];
  const groups = new Map();
  items.forEach((s) => {
    if (!s) {
      return;
    }
    const feasb = str(s.FEASB);
    if (!groups.has(feasb)) {
      groups.set(feasb, []);
    }
    groups.get(feasb).push(s);
  });
  return [...groups.entries()].map(([feasb, list], gi) => {
    const sorted = [...list].sort(
      (a, b) => (Number(str(a.STAGE_SEQ)) || 0) - (Number(str(b.STAGE_SEQ)) || 0)
    );
    const rows = sorted.map((s, i) => buildStageRow(s, i, feasb));
    const current = rows.find((row) => !row.done) || null;
    const doneCount = rows.filter((row) => row.done).length;
    return {
      key: (feasb || "plan") + "-" + gi,
      title: feasb ? "SAP stages · " + feasb : "SAP stages",
      progress: doneCount + " of " + rows.length + " completed",
      trackStyle: "--steps: " + Math.max(rows.length, 1),
      trackClass: TRACK_CLASS,
      currentLabel: current
        ? current.seq + " · " + current.label
        : "All stages completed",
      rows
    };
  });
}

// ---------------------------------------------------------------- RFQ

function buildRfq(r, index) {
  const feasItems =
    r.FEASIBILITY && Array.isArray(r.FEASIBILITY.item)
      ? r.FEASIBILITY.item
      : [];
  const plans = buildStagePlans(r);
  const rfqNumber = str(r.RFQ_ID);
  const dms = str(r.DRAW_DMS);
  const drawing = yesNo(r.DRAW_REQ) + (dms ? " (DMS No. " + dms + ")" : "");
  const feasibilities = feasItems.map((f, i) => buildFeasibility(f, i));
  return {
    key: (rfqNumber || "rfq") + "-" + index,
    summaryFacts: [
      { key: "no", label: "RFQ No.", value: rfqNumber || "—" },
      { key: "status", label: "RFQ Status", value: str(r.RFQ_STATUS) || "—" },
      {
        key: "stage",
        label: "Current SAP stage",
        value: plans.length ? plans[0].currentLabel : "—"
      },
      { key: "drw", label: "Drawing Required", value: drawing },
      { key: "deco", label: "Decoration Required", value: yesNo(r.DECO_REQ) },
      { key: "sample", label: "Sample Required", value: yesNo(r.SAMPLE_REQ_YN) }
    ],
    message: str(r.MESSAGE),
    plans,
    hasPlans: plans.length > 0,
    feasibilities,
    hasFeasibilities: feasibilities.length > 0,
    feasibilityCount:
      feasibilities.length === 1
        ? "1 document"
        : feasibilities.length + " documents",
    // Without a stage plan the feasibility documents are the only progress information: show them open
    detailsOpen: plans.length === 0
  };
}

export default class NpdRfqStatus extends LightningElement {
  @api recordId;

  isLoading = false;
  notice = null; // { variant: 'info'|'warning'|'error', text }
  rfqs = [];
  fetchedAt = "";

  connectedCallback() {
    if (this.recordId) {
      this.load();
    }
  }

  // Refresh: fetch from SAP and apply it to the Opportunity (stage, TAT rows), then refresh the record page
  handleRefresh() {
    this.load(true);
  }

  async load(sync = false) {
    if (this.isLoading) {
      return;
    }
    this.isLoading = true;
    this.notice = null;
    this.setReplay(false);
    try {
      const args = { opportunityId: this.recordId };
      const result = sync ? await syncFromSap(args) : await getRfqStatus(args);
      this.applyResult(result);
      if (sync && result && result.synced) {
        this.setReplay(true);
        this.toastSync(result);
        // Standard path (chevron), highlights panel and TAT related list pick up the new values
        await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
      }
    } catch (error) {
      this.rfqs = [];
      this.notice = { variant: "error", text: this.reduceError(error) };
    } finally {
      this.isLoading = false;
    }
  }

  applyResult(result) {
    const res = result || {};
    if (res.statusCode !== 200) {
      this.rfqs = [];
      this.notice = {
        variant: "error",
        text: res.message || "SAP status could not be retrieved."
      };
      return;
    }
    this.fetchedAt = new Date().toLocaleTimeString([], {
      hour: "2-digit",
      minute: "2-digit"
    });
    const list = Array.isArray(res.rfqs) ? res.rfqs : [];
    this.rfqs = list.map((r, i) => buildRfq(r, i));
    if (res.returnType === "E") {
      this.notice = {
        variant: "warning",
        text: res.returnMessage || res.message || "SAP returned an error."
      };
    } else if (res.returnType === "I" && res.returnMessage) {
      this.notice = { variant: "info", text: res.returnMessage };
    } else if (!this.rfqs.length) {
      this.notice = {
        variant: "info",
        text: "No RFQ has been created in SAP for this opportunity yet."
      };
    }
  }

  // Adds / removes the class that replays the stage fill animation
  setReplay(on) {
    const trackClass = on ? TRACK_CLASS + " track_replay" : TRACK_CLASS;
    this.rfqs = this.rfqs.map((rfq) => ({
      ...rfq,
      plans: rfq.plans.map((plan) => ({ ...plan, trackClass }))
    }));
  }

  toastSync(result) {
    const tat = result.tatWritten
      ? " · " + result.tatWritten + " TAT row" + (result.tatWritten === 1 ? "" : "s") + " updated"
      : "";
    let toast;
    if (result.syncFailed) {
      toast = {
        variant: "warning",
        title: "SAP data loaded, but Salesforce could not be fully updated",
        message: "The error has been logged. Please contact your administrator."
      };
    } else if (result.stageChanged) {
      toast = {
        variant: "success",
        title: "Stage moved: " + result.previousStage + " → " + result.newStage,
        message: "Updated from SAP" + tat
      };
    } else {
      toast = {
        variant: tat ? "success" : "info",
        title: "Up to date with SAP",
        message: "Stage unchanged (" + result.newStage + ")" + tat
      };
    }
    this.dispatchEvent(new ShowToastEvent(toast));
  }

  reduceError(error) {
    const body = error && error.body;
    if (Array.isArray(body)) {
      return body.map((e) => e.message).join(", ");
    }
    return (
      (body && body.message) ||
      (error && error.message) ||
      "Unexpected error while contacting SAP."
    );
  }

  get hasNotice() {
    return !!this.notice;
  }
  get noticeText() {
    return this.notice ? this.notice.text : "";
  }
  get noticeVariant() {
    return this.notice ? this.notice.variant : "info";
  }
  get noticeClass() {
    return "notice notice_" + this.noticeVariant;
  }
  get noticeIcon() {
    return "utility:" + this.noticeVariant;
  }
  get showFetchedAt() {
    return (
      !!this.fetchedAt &&
      !this.isLoading &&
      !(this.notice && this.notice.variant === "error")
    );
  }
  get fetchedAtLabel() {
    return "Fetched from SAP at " + this.fetchedAt;
  }
}