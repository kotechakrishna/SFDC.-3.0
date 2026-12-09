import { LightningElement, api, track } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { loadScript } from "lightning/platformResourceLoader";
import getImportMetadataApex from "@salesforce/apex/GenericImportController.getImportMetadata";
import previewRecordsApex from "@salesforce/apex/GenericImportController.previewRecords";
import importRecordsApex from "@salesforce/apex/GenericImportController.importRecords";
import getDuplicateMatchesApex from "@salesforce/apex/GenericImportController.getDuplicateMatches";
import SHEETJS from "@salesforce/resourceUrl/SheetJS";

// Reusable CSV/Excel import component. Everything object-specific (which object,
// field set, mandatory fields, duplicate rule, fuzzy matching, special
// validation) lives server-side in an ImportObjectConfig chosen by `configKey`;
// this component only does file parsing, field-set-driven column mapping, the
// preview/commit UX and the results table.

const DUPLICATE_ACTION_OPTIONS = [
  { label: "Discard", value: "Discard" },
  { label: "Create Anyway", value: "CreateAnyway" }
];

const BOM_PATTERN = /^\uFEFF/;

function normalizeHeader(header) {
  // Strip the custom-field API suffix ("__c") before stripping non-letters, so
  // "Lead_Type__c" normalizes to "leadtype" just like the label "Lead Type".
  const withoutCustomSuffix = (header || "")
    .toString()
    .trim()
    .replace(/__c$/i, "");
  return withoutCustomSuffix.toLowerCase().replace(/[^a-z]/g, "");
}

const IGNORED_HEADER_KEYS = new Set([
  normalizeHeader("Import Status"),
  normalizeHeader("Error Message")
]);

// A header shorter than this is never fuzzy-matched — short strings are too
// likely to coincidentally prefix an unrelated field and guess wrong.
const MIN_FUZZY_HEADER_LENGTH = 3;

function isPrefixMatch(a, b) {
  return a.length > 0 && b.length > 0 && (a.startsWith(b) || b.startsWith(a));
}

export default class GenericImport extends LightningElement {
  // Chosen by the thin per-object wrapper (importLeads / importCompetitors) or
  // by a Lightning App Builder property. Defaults to Lead so a bare tab works.
  @api configKey = "Lead";

  @track parsedRows = [];
  @track results = [];
  @track resolvedColumns = [];
  @track displayRows = [];
  duplicateActionOptions = DUPLICATE_ACTION_OPTIONS;

  successCount = 0;
  failureCount = 0;
  importCompleted = false;

  isBusy = false;
  spinnerText = "Loading...";
  dropZoneActive = false;
  selectedFileName = "";
  sheetJsLoadPromise = null;

  showDuplicateModal = false;
  @track duplicateModalRecords = [];
  duplicateModalLoading = false;
  duplicateModalError = "";
  duplicateModalRowNumber = null;

  // From GenericImportController.getImportMetadata — the single source of truth
  // for template headers, header matching, mandatory columns and the duplicate
  // match keys. Fetched once per configKey.
  objectLabel = "Record";
  objectApiName = "";
  templateFields = [];
  mandatoryApiNames = [];
  mandatoryAliases = {};
  duplicateMatchApiNames = [];
  headerAliases = {};
  fieldHeaderMap = {};
  fuzzyCandidates = [];
  metadataReadyPromise = Promise.resolve();

  connectedCallback() {
    this.metadataReadyPromise = getImportMetadataApex({
      configKey: this.configKey
    })
      .then((meta) => {
        this.objectLabel = meta.objectLabel || "Record";
        this.objectApiName = meta.objectApiName || "";
        this.templateFields = meta.fields || [];
        this.mandatoryApiNames = meta.mandatoryApiNames || [];
        this.mandatoryAliases = meta.mandatoryAliases || {};
        this.duplicateMatchApiNames = meta.duplicateMatchApiNames || [];
        this.headerAliases = meta.headerAliases || {};
        this.buildFieldMaps();
      })
      .catch((error) => {
        this.templateFields = [];
        this.fieldHeaderMap = {};
        this.fuzzyCandidates = [];
        this.showToast(
          "Unable to load import configuration",
          this.extractErrorMessage(error),
          "error"
        );
      });
  }

  // ---------------- derived labels ----------------

  get importTitle() {
    return `Import ${this.objectLabel}s`;
  }
  get importButtonLabel() {
    return `Import ${this.objectLabel}s`;
  }
  get resultsHeading() {
    return this.importCompleted ? "Import Results" : "Records Preview";
  }
  get noMatchText() {
    return `No matching existing ${this.objectLabel} records were found.`;
  }
  get duplicateModalHeading() {
    return this.duplicateModalRowNumber
      ? `Matching Existing ${this.objectLabel} Record(s) — Row ${this.duplicateModalRowNumber}`
      : `Matching Existing ${this.objectLabel} Record(s)`;
  }
  get templateHeaders() {
    return this.templateFields.map((f) => f.label);
  }

  // ---------------- field-set-driven header mapping ----------------

  buildFieldMaps() {
    const map = {};
    const fuzzyCandidates = [];
    this.templateFields.forEach((f) => {
      map[normalizeHeader(f.label)] = f.apiName;
      map[normalizeHeader(f.apiName)] = f.apiName;
      fuzzyCandidates.push({
        normalizedLabel: normalizeHeader(f.label),
        normalizedApiName: normalizeHeader(f.apiName),
        apiName: f.apiName
      });
    });
    // Alias targets that may not be createable field-set members themselves
    // (e.g. Lead "Name", "CountryCode") still need to map on re-upload.
    const mappable = new Set(this.templateFields.map((f) => f.apiName));
    Object.values(this.mandatoryAliases).forEach((aliases) =>
      (aliases || []).forEach((a) => mappable.add(a))
    );
    Object.keys(this.headerAliases).forEach((normalizedAlias) => {
      const apiName = this.headerAliases[normalizedAlias];
      if (mappable.has(apiName)) {
        map[normalizeHeader(normalizedAlias)] = apiName;
      }
    });
    this.fieldHeaderMap = map;
    this.fuzzyCandidates = fuzzyCandidates;
  }

  labelForApiName(apiName) {
    const field = this.templateFields.find(
      (f) => f.apiName.toLowerCase() === apiName.toLowerCase()
    );
    return field ? field.label : apiName;
  }

  findFuzzyMatch(normalizedHeader) {
    if (
      !normalizedHeader ||
      normalizedHeader.length < MIN_FUZZY_HEADER_LENGTH
    ) {
      return null;
    }
    const matches = this.fuzzyCandidates.filter(
      (c) =>
        isPrefixMatch(normalizedHeader, c.normalizedLabel) ||
        isPrefixMatch(normalizedHeader, c.normalizedApiName)
    );
    const uniqueApiNames = new Set(matches.map((m) => m.apiName));
    return uniqueApiNames.size === 1 ? matches[0].apiName : null;
  }

  // ---------------- getters ----------------

  get dropZoneClass() {
    return this.dropZoneActive ? "il-drop-zone il-drag-active" : "il-drop-zone";
  }
  get totalRecords() {
    return this.parsedRows.length;
  }
  get hasResults() {
    return this.displayRows.length > 0;
  }
  get isImportDisabled() {
    return this.isBusy || this.parsedRows.length === 0;
  }

  // ---------------- drag & drop / file selection ----------------

  handleDragOver(event) {
    event.preventDefault();
    this.dropZoneActive = true;
  }
  handleDragLeave() {
    this.dropZoneActive = false;
  }
  handleDrop(event) {
    event.preventDefault();
    this.dropZoneActive = false;
    const files = event.dataTransfer && event.dataTransfer.files;
    if (files && files.length > 0) {
      this.processFile(files[0]);
    }
  }
  handleBrowseClick() {
    const input = this.template.querySelector(".il-hidden-input");
    if (input) {
      input.click();
    }
  }
  handleFileSelected(event) {
    const files = event.target.files;
    if (files && files.length > 0) {
      this.processFile(files[0]);
    }
  }
  handleRefresh() {
    this.parsedRows = [];
    this.resetResultsState();
    this.selectedFileName = "";
    const input = this.template.querySelector(".il-hidden-input");
    if (input) {
      input.value = null;
    }
  }
  resetResultsState() {
    this.results = [];
    this.resolvedColumns = [];
    this.displayRows = [];
    this.successCount = 0;
    this.failureCount = 0;
    this.importCompleted = false;
  }

  processFile(file) {
    this.selectedFileName = file.name;
    this.resetResultsState();
    const extension = file.name.split(".").pop().toLowerCase();
    const isCsv = extension === "csv";
    const isExcel = extension === "xls" || extension === "xlsx";
    if (!isCsv && !isExcel) {
      this.parsedRows = [];
      this.showToast(
        "Unsupported file",
        "Please upload a CSV (.csv) or Excel (.xls/.xlsx) file.",
        "error"
      );
      return;
    }
    this.isBusy = true;
    this.spinnerText = "Reading file...";
    const gridPromise = isCsv
      ? this.readAsText(file).then((text) => this.gridFromCsv(text))
      : this.loadSheetJs()
          .then(() => this.readAsArrayBuffer(file))
          .then((buffer) => this.gridFromExcel(buffer));
    gridPromise
      .then((grid) => this.metadataReadyPromise.then(() => grid))
      .then((grid) => {
        this.handleParsedGrid(grid);
        if (this.parsedRows.length === 0) {
          return undefined;
        }
        this.spinnerText = "Checking for duplicates...";
        return this.runPreview();
      })
      .catch((err) => this.handleParseError(err))
      .finally(() => {
        this.isBusy = false;
      });
  }

  runPreview() {
    const rows = this.parsedRows.map((r) => this.toApexRow(r));
    return previewRecordsApex({
      configKey: this.configKey,
      rowsJson: JSON.stringify(rows)
    })
      .then((summary) => {
        this.results = summary.results || [];
        this.displayRows = this.buildDisplayRows(this.results);
      })
      .catch((error) => {
        this.showToast(
          "Unable to check for duplicates",
          this.extractErrorMessage(error),
          "error"
        );
      });
  }

  handleParsedGrid(grid) {
    if (!grid || grid.length === 0) {
      this.parsedRows = [];
      this.resolvedColumns = [];
      return;
    }
    const headerCells = grid[0];
    const { columnTargets, unmatchedHeaders } =
      this.resolveColumnMapping(headerCells);
    this.checkRequiredColumns(columnTargets);
    this.warnIfColumnsUnmatched(unmatchedHeaders);
    this.resolvedColumns = this.buildResolvedColumns(columnTargets);
    this.parsedRows = this.finalizeRows(grid, columnTargets);
  }

  buildResolvedColumns(columnTargets) {
    const columns = [];
    const seen = new Set();
    columnTargets.forEach((apiName) => {
      if (!apiName || seen.has(apiName)) {
        return;
      }
      seen.add(apiName);
      columns.push({ key: apiName, label: this.labelForApiName(apiName) });
    });
    return columns;
  }

  handleParseError(err) {
    // eslint-disable-next-line no-console
    console.error("File parse error", err);
    this.showToast(
      "Unable to read file",
      err && err.message ? err.message : "The file could not be parsed.",
      "error"
    );
  }

  readAsText(file) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(reader.result);
      reader.onerror = () => reject(reader.error);
      reader.readAsText(file);
    });
  }
  readAsArrayBuffer(file) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(reader.result);
      reader.onerror = () => reject(reader.error);
      reader.readAsArrayBuffer(file);
    });
  }
  loadSheetJs() {
    if (!this.sheetJsLoadPromise) {
      this.sheetJsLoadPromise = loadScript(this, SHEETJS);
    }
    return this.sheetJsLoadPromise;
  }

  gridFromCsv(text) {
    const cleanText = (text || "").replace(BOM_PATTERN, "");
    const lines = cleanText
      .split(/\r\n|\n|\r/)
      .filter((line) => line.trim().length > 0);
    return lines.map((line) => this.parseCsvLine(line));
  }
  gridFromExcel(arrayBuffer) {
    const workbook = window.XLSX.read(new Uint8Array(arrayBuffer), {
      type: "array"
    });
    const sheet = workbook.Sheets[workbook.SheetNames[0]];
    const grid = window.XLSX.utils.sheet_to_json(sheet, {
      header: 1,
      defval: "",
      raw: false
    });
    return grid
      .map((row) =>
        row.map((cell) => {
          return cell === null || cell === undefined ? "" : String(cell).trim();
        })
      )
      .filter((row) => row.some((cell) => cell !== ""));
  }

  resolveColumnMapping(headerCells) {
    const columnTargets = [];
    const unmatchedHeaders = [];
    headerCells.forEach((header, colIndex) => {
      const normalized = normalizeHeader(header);
      if (IGNORED_HEADER_KEYS.has(normalized)) {
        columnTargets.push(null);
        return;
      }
      const apiName =
        this.fieldHeaderMap[normalized] || this.findFuzzyMatch(normalized);
      if (apiName) {
        columnTargets.push(apiName);
        return;
      }
      columnTargets.push(null);
      const trimmedHeader = (header || "").toString().trim();
      if (trimmedHeader.length > 0) {
        unmatchedHeaders.push({ colIndex, header: trimmedHeader });
      }
    });
    return { columnTargets, unmatchedHeaders };
  }

  finalizeRows(grid, columnTargets) {
    const rows = [];
    for (let i = 1; i < grid.length; i++) {
      const cells = grid[i];
      const row = { rowNumber: i, otherFields: {}, cells: {} };
      columnTargets.forEach((apiName, idx) => {
        if (!apiName) {
          return;
        }
        const value = (cells[idx] || "").toString().trim();
        row.cells[apiName] = value;
        if (value) {
          row.otherFields[apiName] = value;
        }
      });
      rows.push(row);
    }
    return rows;
  }

  checkRequiredColumns(columnTargets) {
    const presentLower = new Set(
      columnTargets.filter(Boolean).map((a) => a.toLowerCase())
    );
    const missing = [];
    this.mandatoryApiNames.forEach((apiName) => {
      const aliases = this.mandatoryAliases[apiName] || [];
      const satisfied =
        presentLower.has(apiName.toLowerCase()) ||
        aliases.some((alias) => presentLower.has(alias.toLowerCase()));
      if (!satisfied) {
        missing.push(apiName);
      }
    });
    if (missing.length === 0) {
      return;
    }
    const missingLabels = missing.map((apiName) =>
      this.labelForApiName(apiName)
    );
    this.showToast(
      "Column mapping warning",
      `Could not find a column for ${missingLabels.join(", ")} in the uploaded file. ` +
        `Make sure the header row uses either the field label (e.g. "${missingLabels[0]}") or the API name (e.g. "${missing[0]}").`,
      "warning"
    );
  }

  warnIfColumnsUnmatched(unmatchedHeaders) {
    if (!unmatchedHeaders || unmatchedHeaders.length === 0) {
      return;
    }
    const headerNames = unmatchedHeaders.map((u) => u.header).join(", ");
    this.showToast(
      "Some columns ignored",
      `The following column(s) could not be matched to a Salesforce ${this.objectLabel} field and were not imported: ${headerNames}.`,
      "warning"
    );
  }

  parseCsvLine(line) {
    const result = [];
    let current = "";
    let inQuotes = false;
    for (let i = 0; i < line.length; i++) {
      const char = line[i];
      if (inQuotes) {
        if (char === '"' && line[i + 1] === '"') {
          current += '"';
          i++;
        } else if (char === '"') {
          inQuotes = false;
        } else {
          current += char;
        }
      } else if (char === '"') {
        inQuotes = true;
      } else if (char === ",") {
        result.push(current);
        current = "";
      } else {
        current += char;
      }
    }
    result.push(current);
    return result;
  }

  // ---------------- import ----------------

  toApexRow(row) {
    return {
      rowNumber: row.rowNumber,
      otherFields: row.otherFields || {}
    };
  }

  handleImportClick() {
    if (this.parsedRows.length === 0) {
      return;
    }
    this.isBusy = true;
    this.spinnerText = "Importing records...";
    const displayRowByNumber = new Map(
      this.displayRows.map((r) => [r.rowNumber, r])
    );
    const rows = this.parsedRows.map((r) => {
      const apexRow = this.toApexRow(r);
      const displayRow = displayRowByNumber.get(r.rowNumber);
      apexRow.duplicateAction =
        displayRow && displayRow.isDuplicate
          ? displayRow.duplicateAction || "Discard"
          : "";
      return apexRow;
    });
    importRecordsApex({
      configKey: this.configKey,
      rowsJson: JSON.stringify(rows)
    })
      .then((summary) => {
        this.results = summary.results || [];
        this.displayRows = this.buildDisplayRows(this.results);
        this.successCount = summary.successCount || 0;
        this.failureCount = summary.failureCount || 0;
        this.importCompleted = true;
        this.showImportSummaryToast(this.successCount, this.failureCount);
      })
      .catch((error) => {
        this.showToast(
          "Import error",
          this.extractErrorMessage(error),
          "error"
        );
      })
      .finally(() => {
        this.isBusy = false;
      });
  }

  showImportSummaryToast(success, failed) {
    if (failed === 0) {
      this.showToast(
        "Import complete",
        `${success} ${this.objectLabel} record(s) created successfully.`,
        "success"
      );
    } else {
      this.showToast(
        "Import completed with errors",
        `${success} succeeded, ${failed} failed. See the results table below.`,
        "warning"
      );
    }
  }

  handleDuplicateActionChange(event) {
    const rowNumber = Number(event.currentTarget.dataset.row);
    const action = event.detail.value;
    this.displayRows = this.displayRows.map((row) => {
      return row.rowNumber === rowNumber
        ? { ...row, duplicateAction: action }
        : row;
    });
  }

  get duplicateModalHasNoRecords() {
    return (
      !this.duplicateModalLoading &&
      !this.duplicateModalError &&
      this.duplicateModalRecords.length === 0
    );
  }

  getOtherFieldValue(row, apiName) {
    if (!row || !row.otherFields) {
      return "";
    }
    const foundKey = Object.keys(row.otherFields).find(
      (k) => k.toLowerCase() === apiName.toLowerCase()
    );
    return foundKey ? row.otherFields[foundKey] : "";
  }

  handleShowDuplicateInfo(event) {
    const rowNumber = Number(event.currentTarget.dataset.row);
    const parsedRow = this.parsedRows.find((r) => r.rowNumber === rowNumber);
    if (!parsedRow) {
      return;
    }
    this.duplicateModalRowNumber = rowNumber;
    this.duplicateModalRecords = [];
    this.duplicateModalError = "";
    this.duplicateModalLoading = true;
    this.showDuplicateModal = true;

    // Build the match-key map generically from the config's duplicate fields.
    const matchKeys = {};
    this.duplicateMatchApiNames.forEach((apiName) => {
      matchKeys[apiName] = this.duplicateKeyValueForRow(parsedRow, apiName);
    });

    getDuplicateMatchesApex({
      configKey: this.configKey,
      matchKeysJson: JSON.stringify(matchKeys)
    })
      .then((result) => {
        const columns = (result && result.columns) || [];
        const records = (result && result.records) || [];
        this.duplicateModalRecords = records.map((rec, index) => ({
          recordId: rec.recordId,
          recordUrl: `/lightning/r/${this.objectApiName}/${rec.recordId}/view`,
          heading: `Existing ${this.objectLabel} Record ${index + 1}`,
          fields: columns.map((col) => ({
            key: `${rec.recordId}-${col.apiName}`,
            label: col.label,
            value: (rec.fieldValues && rec.fieldValues[col.apiName]) || ""
          }))
        }));
      })
      .catch((error) => {
        this.duplicateModalError = this.extractErrorMessage(error);
      })
      .finally(() => {
        this.duplicateModalLoading = false;
      });
  }

  // Client-side mirror of the server's duplicateKeyValue: for a synthetic
  // "Name" key with no Name column, fall back to First + Last.
  duplicateKeyValueForRow(row, apiName) {
    const direct = this.getOtherFieldValue(row, apiName);
    if (direct) {
      return direct;
    }
    if (apiName.toLowerCase() === "name") {
      return [
        this.getOtherFieldValue(row, "FirstName"),
        this.getOtherFieldValue(row, "LastName")
      ]
        .filter(Boolean)
        .join(" ");
    }
    return "";
  }

  handleCloseDuplicateModal() {
    this.showDuplicateModal = false;
    this.duplicateModalRecords = [];
    this.duplicateModalError = "";
    this.duplicateModalRowNumber = null;
  }

  statusClassFor(status) {
    if (status === "Success") {
      return "slds-badge slds-theme_success";
    }
    if (status === "Valid") {
      return "slds-badge slds-theme_info";
    }
    if (status === "Duplicate Record") {
      return "slds-badge slds-theme_warning";
    }
    if (status === "Discarded") {
      return "slds-badge";
    }
    return "slds-badge slds-theme_error";
  }

  statusRank(status) {
    if (status === "Duplicate Record") {
      return 0;
    }
    if (status === "Failed") {
      return 1;
    }
    return 2;
  }

  buildDisplayRows(results) {
    const resultByRow = new Map((results || []).map((r) => [r.rowNumber, r]));
    const rows = this.parsedRows.map((row) => {
      const result = resultByRow.get(row.rowNumber);
      const status = result ? result.status : "Failed";
      const isDuplicate = status === "Duplicate Record";
      const recordId = (result && result.recordId) || "";
      // Successfully created rows get a "View Record" link (opens in a new tab).
      const isSuccess = status === "Success" && !!recordId;
      const cells = this.resolvedColumns.map((col) => ({
        key: col.key,
        value: row.cells[col.key] || ""
      }));
      return {
        rowNumber: row.rowNumber,
        status,
        statusClass: this.statusClassFor(status),
        errorMessage: (result && result.errorMessage) || "",
        recordId,
        isSuccess,
        recordUrl: isSuccess
          ? `/lightning/r/${this.objectApiName}/${recordId}/view`
          : "",
        isDuplicate,
        duplicateAction: isDuplicate ? "Discard" : "",
        actionInputName: `duplicateAction-${row.rowNumber}`,
        cells
      };
    });
    return rows.sort(
      (a, b) => this.statusRank(a.status) - this.statusRank(b.status)
    );
  }

  handleDownloadTemplate() {
    const headers = this.templateHeaders;
    if (headers.length === 0) {
      this.showToast(
        "Template unavailable",
        "Field metadata is still loading. Please try again in a moment.",
        "warning"
      );
      return;
    }
    this.downloadCsv(
      headers,
      [],
      `${this.objectLabel}_Import_Sample_Template.csv`
    );
    this.showToast(
      "Template downloaded",
      "Sample import template downloaded.",
      "success"
    );
  }

  // For Lead, "Download Import Results" should surface only the rows that need
  // attention rather than the full imported set: 'Failed' (validation/import
  // failures), plus duplicates in either stage the results table can be shown at
  // - 'Duplicate Record' (unresolved, preview stage) and 'Discarded' (resolved
  // duplicate that was skipped, post-commit stage). 'Success' and 'Valid' rows
  // are the non-duplicate records that must NOT appear.
  // Scoped to configKey === 'Lead' only, per request, so Competitor (and any
  // other future object) keeps the original "include all records" behavior.
  EXPORT_ONLY_FAILED_AND_DUPLICATES = true;
  ATTENTION_STATUSES = new Set(["Failed", "Duplicate Record", "Discarded"]);

  handleDownloadResults() {
    if (this.displayRows.length === 0) {
      return;
    }

    // Original "include all records" behavior - preserved, currently bypassed
    // for Lead by the filter below. Flip EXPORT_ONLY_FAILED_AND_DUPLICATES to
    // false (or narrow the configKey check) to restore it.
    // const rowsToExport = this.displayRows;

    const rowsToExport =
      this.EXPORT_ONLY_FAILED_AND_DUPLICATES && this.configKey === "Lead"
        ? this.displayRows.filter((row) =>
            this.ATTENTION_STATUSES.has(row.status)
          )
        : this.displayRows;

    if (rowsToExport.length === 0) {
      this.showToast(
        "Nothing to download",
        "No failed or duplicate records to report.",
        "success"
      );
      return;
    }

    const headers = [
      ...this.resolvedColumns.map((c) => c.label),
      "Import Status",
      "Error Message"
    ];
    const rows = rowsToExport.map((row) => {
      const rowCells = row.cells.map((c) => c.value);
      rowCells.push(row.status, row.errorMessage || "");
      return rowCells;
    });
    this.downloadCsv(headers, rows, `${this.objectLabel}_Import_Results.csv`);
    this.showToast(
      "Results downloaded",
      "Import results downloaded.",
      "success"
    );
  }

  downloadCsv(headers, rows, filename) {
    const escapeCell = (val) => {
      const str = val === null || val === undefined ? "" : String(val);
      if (str.includes(",") || str.includes('"') || str.includes("\n")) {
        return '"' + str.replace(/"/g, '""') + '"';
      }
      return str;
    };
    const lines = [headers.map(escapeCell).join(",")];
    rows.forEach((row) => {
      lines.push(row.map(escapeCell).join(","));
    });
    const csvContent = lines.join("\r\n");
    this.triggerDownload(
      new Blob([csvContent], { type: "application/octet-stream" }),
      filename
    );
  }

  triggerDownload(blob, filename) {
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = filename;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
  }

  extractErrorMessage(error) {
    if (error && error.body && error.body.message) {
      return error.body.message;
    }
    if (error && error.message) {
      return error.message;
    }
    return "An unknown error occurred.";
  }

  showToast(title, message, variant) {
    this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
  }
}