import { LightningElement, api, track, wire } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import {
  getRecord,
  getRecordNotifyChange,
  getFieldValue
} from "lightning/uiRecordApi";
import { refreshApex } from "@salesforce/apex";
import { loadScript } from "lightning/platformResourceLoader";
import updateAccountFromCsvApex from "@salesforce/apex/AccountImportExportController.updateAccountFromCsv";
import exportAccountDetailApex from "@salesforce/apex/AccountImportExportController.exportAccountDetail";
import getCsvTemplateFieldsApex from "@salesforce/apex/AccountImportExportController.getCsvTemplateFields";
import NAME_FIELD from "@salesforce/schema/Account.Name";
import STATUS_FIELD from "@salesforce/schema/Account.Accout_Status__c";
import SHEETJS from "@salesforce/resourceUrl/SheetJS";

// Account Status values that are export-only: the Upload card is hidden and
// only Download PDF is shown. Every other status can be updated by CSV/Excel.
// Kept in sync with AccountImportExportController.EXPORT_ONLY_STATUSES, which
// enforces the same rule server-side.
const EXPORT_ONLY_STATUSES = new Set(["Active"]);

const BOM_PATTERN = /^\uFEFF/;

export function normalizeHeader(header) {
  // Strip the custom-field API suffix ("__c") before stripping non-letters,
  // so "Mobile__c" normalizes to "mobile" just like the label "Mobile".
  // Digits are kept so "Street", "Street 2" and "Street 3" (and
  // Address_Line_1/2/3__c) stay distinct columns instead of collapsing
  // into one key that only the first field set member claims.
  const withoutCustomSuffix = (header || "")
    .toString()
    .trim()
    .replace(/__c$/i, "");
  return withoutCustomSuffix.toLowerCase().replace(/[^a-z0-9]/g, "");
}

export default class AccountUpdateExport extends LightningElement {
  @api recordId;

  @track parsedRows = [];
  @track results = [];

  isBusy = false;
  spinnerText = "Loading...";
  dropZoneActive = false;
  selectedFileName = "";
  sheetJsLoadPromise = null;

  @wire(getRecord, {
    recordId: "$recordId",
    fields: [NAME_FIELD, STATUS_FIELD]
  })
  wiredAccount;

  // Loaded eagerly (not just on click) purely to show a live "N fields from
  // the configured field set" hint on the Download PDF card — since it's
  // cacheable, this doesn't cost an extra round trip: handleDownloadPdf's
  // imperative call below reuses the same cached response.
  @wire(exportAccountDetailApex, { accountId: "$recordId" })
  wiredExportPreview;

  // CSV template columns and the only fields an upload can write, from the
  // "CSV Template Fields" (CSV_Template_Fields) Account field set.
  @wire(getCsvTemplateFieldsApex)
  wiredTemplateFields;

  get accountName() {
    return this.wiredAccount && this.wiredAccount.data
      ? getFieldValue(this.wiredAccount.data, NAME_FIELD)
      : "";
  }

  get accountStatus() {
    return this.wiredAccount && this.wiredAccount.data
      ? getFieldValue(this.wiredAccount.data, STATUS_FIELD)
      : null;
  }

  // Hidden until the record has loaded, so an Active Account never flashes
  // the Upload card before its status is known.
  get isRecordLoaded() {
    return !!(this.wiredAccount && this.wiredAccount.data);
  }

  get canUpdate() {
    return this.isRecordLoaded && !EXPORT_ONLY_STATUSES.has(this.accountStatus);
  }

  get isExportOnly() {
    return this.isRecordLoaded && !this.canUpdate;
  }

  get exportOnlyMessage() {
    return `Account Status is "${this.accountStatus}", so this Account can only be exported as a PDF. CSV/Excel updates are not allowed for Active Accounts.`;
  }

  // The PDF card takes the full row when it's the only card shown.
  get pdfColumnClass() {
    return this.canUpdate
      ? "slds-col slds-size_1-of-1 slds-large-size_1-of-2 aie-equal-col"
      : "slds-col slds-size_1-of-1 aie-equal-col";
  }

  get headerSubtitle() {
    const name = this.accountName
      ? `"${this.accountName}"`
      : "the current Account";
    return this.canUpdate
      ? `Update ${name} via CSV/Excel or export it as a PDF`
      : `Export ${name} as a PDF`;
  }

  get pdfFieldSetLabel() {
    return this.wiredExportPreview && this.wiredExportPreview.data
      ? this.wiredExportPreview.data.fieldSetLabel
      : "";
  }

  get pdfFieldCount() {
    const data = this.wiredExportPreview && this.wiredExportPreview.data;
    return data && Array.isArray(data.fields) ? data.fields.length : null;
  }

  get hasPdfFieldPreview() {
    return this.pdfFieldCount !== null;
  }

  get pdfPreviewErrorMessage() {
    return this.wiredExportPreview && this.wiredExportPreview.error
      ? this.extractErrorMessage(this.wiredExportPreview.error)
      : "";
  }

  get hasPdfPreviewError() {
    return !!this.pdfPreviewErrorMessage;
  }

  get templateFields() {
    return (this.wiredTemplateFields && this.wiredTemplateFields.data) || [];
  }

  // Maps a normalized column header (field set label or API name) to the
  // field's API name. The first field to claim a normalized key wins.
  get headerMap() {
    const map = {};
    this.templateFields.forEach((f) => {
      [f.label, f.apiName].forEach((header) => {
        const key = normalizeHeader(header);
        if (key && !map[key]) {
          map[key] = f.apiName;
        }
      });
    });
    return map;
  }

  get dropZoneClass() {
    return this.dropZoneActive
      ? "aie-drop-zone aie-drag-active"
      : "aie-drop-zone";
  }

  get totalRecords() {
    return this.parsedRows.length;
  }

  get hasResults() {
    return this.results.length > 0;
  }

  get failedResults() {
    return this.results.filter((r) => !r.success);
  }

  get hasFailures() {
    return this.failedResults.length > 0;
  }

  get isUpdateDisabled() {
    return (
      this.isBusy ||
      this.parsedRows.length !== 1 ||
      !this.recordId ||
      !this.canUpdate
    );
  }

  get isDownloadPdfDisabled() {
    return this.isBusy || !this.recordId;
  }

  // ---------------- Drag & drop / file selection ----------------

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
    const input = this.template.querySelector(".aie-hidden-input");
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
    this.results = [];
    this.selectedFileName = "";
    const input = this.template.querySelector(".aie-hidden-input");
    if (input) {
      input.value = null;
    }
  }

  // CSV and Excel are read differently (text vs. binary) but funnel into the
  // exact same buildRowsFromGrid() below, so both file types are parsed,
  // column-mapped, validated, and updated identically from this point on.
  processFile(file) {
    this.selectedFileName = file.name;
    this.results = [];
    const extension = file.name.split(".").pop().toLowerCase();
    const isCsv = extension === "csv";
    const isExcel = extension === "xls" || extension === "xlsx";

    if (!isCsv && !isExcel) {
      this.showToast(
        "Unsupported file",
        "Please upload a CSV (.csv) or Excel (.xls/.xlsx) file.",
        "error"
      );
      this.parsedRows = [];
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
      .then((grid) => {
        const rows = this.buildRowsFromGrid(grid);
        // This component can only ever update the single Account it is
        // open on, so a file describing more than one record is rejected
        // outright rather than guessing which row applies.
        if (rows.length > 1) {
          this.parsedRows = [];
          this.showToast(
            "Too many records",
            `The uploaded file contains ${rows.length} data rows. This component can only update the currently opened Account, so upload a file with a single data row.`,
            "error"
          );
          return;
        }
        if (rows.length === 0) {
          this.showToast(
            "No data found",
            "The uploaded file does not contain any data rows.",
            "warning"
          );
        }
        this.parsedRows = rows;
      })
      .catch((err) => this.handleParseError(err))
      .finally(() => {
        this.isBusy = false;
      });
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

  // Loaded lazily (only when an Excel file is actually uploaded) and cached
  // on the instance so a second Excel upload in the same session doesn't
  // re-fetch/re-execute the library.
  loadSheetJs() {
    if (!this.sheetJsLoadPromise) {
      this.sheetJsLoadPromise = loadScript(this, SHEETJS);
    }
    return this.sheetJsLoadPromise;
  }

  // ---------------- Parser ----------------

  // Turns raw CSV text into a 2D grid of cell strings (header row + data
  // rows) — the same shape gridFromExcel produces below, so both feed the
  // single buildRowsFromGrid() mapping/validation path.
  gridFromCsv(text) {
    // Strip a UTF-8 BOM (common when a CSV is saved from Excel) so it
    // doesn't get stuck onto the first header cell and break its mapping.
    const cleanText = (text || "").replace(BOM_PATTERN, "");
    const lines = cleanText
      .split(/\r\n|\n|\r/)
      .filter((line) => line.trim().length > 0);
    return lines.map((line) => this.parseCsvLine(line));
  }

  // Turns an uploaded .xls/.xlsx file's raw bytes into the same 2D grid
  // shape gridFromCsv produces, using the SheetJS library loaded from the
  // SheetJS static resource. Only the first worksheet is read — this
  // component only ever updates a single Account, so there's no notion of
  // "which sheet" beyond the first.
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

  // Maps a grid's header row to CSV template field API names and builds one
  // { rowNumber, values: { apiName: value } } object per data row. Columns
  // that aren't in the CSV Template Fields field set are ignored. Shared by
  // CSV and Excel uploads.
  buildRowsFromGrid(grid) {
    if (!grid || grid.length === 0) {
      return [];
    }
    const headerMap = this.headerMap;
    const headerApiNames = grid[0].map((h) => headerMap[normalizeHeader(h)]);
    if (!headerApiNames.some((apiName) => !!apiName)) {
      this.showToast(
        "Column mapping warning",
        "None of the uploaded file's columns matched a field in the CSV template.",
        "warning"
      );
    }

    const rows = [];
    for (let i = 1; i < grid.length; i++) {
      const cells = grid[i];
      const values = {};
      headerApiNames.forEach((apiName, idx) => {
        if (apiName) {
          values[apiName] = (cells[idx] || "").trim();
        }
      });
      rows.push({ rowNumber: i, values });
    }
    return rows;
  }

  // Minimal RFC4180-style CSV line splitter that supports quoted fields.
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

  // ---------------- Update ----------------

  handleUpdateClick() {
    if (this.parsedRows.length !== 1 || !this.recordId) {
      return;
    }
    if (!this.canUpdate) {
      this.showToast("Update not allowed", this.exportOnlyMessage, "warning");
      return;
    }

    const row = this.parsedRows[0];

    this.isBusy = true;
    this.spinnerText = "Updating account...";

    // Blank cells are left out, so they don't change the existing value.
    const fieldValues = {};
    Object.keys(row.values).forEach((apiName) => {
      if (row.values[apiName]) {
        fieldValues[apiName] = row.values[apiName];
      }
    });

    updateAccountFromCsvApex({
      accountId: this.recordId,
      rowJson: JSON.stringify({ fieldValues })
    })
      .then((result) => {
        this.results = [
          {
            rowNumber: row.rowNumber,
            success: result.success,
            accountName: result.accountName,
            errorMessage: result.errorMessage
          }
        ];
        if (result.success) {
          this.showToast(
            "Update complete",
            `${result.updatedFieldCount} field(s) on "${result.accountName}" were updated successfully.`,
            "success"
          );
          // Tells LDS the record changed server-side so every
          // component on this record page — including the standard
          // highlights panel and detail sections — refreshes itself
          // with the new values, without a full page reload.
          // Also invalidates the cached export preview (reused by
          // handleDownloadPdf to avoid a redundant Apex call), so a
          // PDF downloaded right after this update reflects the new
          // values instead of stale cached ones.
          return Promise.all([
            getRecordNotifyChange([{ recordId: this.recordId }]),
            refreshApex(this.wiredExportPreview)
          ]);
        }
        this.showToast(
          "Update failed",
          result.errorMessage ||
            "The uploaded data failed validation. See the error table below.",
          "error"
        );
        return undefined;
      })
      .catch((error) => {
        this.showToast(
          "Update error",
          this.extractErrorMessage(error),
          "error"
        );
      })
      .finally(() => {
        this.isBusy = false;
      });
  }

  // ---------------- Export ----------------

  handleDownloadPdf() {
    if (!this.recordId) {
      this.showToast(
        "No record found",
        "Open this component from an Account record to export its details.",
        "warning"
      );
      return;
    }

    // The eager wire above (used for the "N fields" preview) already
    // fetched this exact data — reuse it instead of firing a second,
    // redundant Apex round trip on every click, which was needlessly
    // doubling the wait before the PDF appeared.
    if (this.wiredExportPreview && this.wiredExportPreview.data) {
      this.renderPdf(this.wiredExportPreview.data);
      return;
    }

    this.isBusy = true;
    this.spinnerText = "Generating PDF...";

    exportAccountDetailApex({ accountId: this.recordId })
      .then((result) => {
        this.renderPdf(result);
      })
      .catch((error) => {
        this.showToast(
          "Export error",
          this.extractErrorMessage(error),
          "error"
        );
      })
      .finally(() => {
        this.isBusy = false;
      });
  }

  renderPdf(result) {
    this.downloadPdf(result);
    this.showToast("Export ready", "Your PDF has been generated.", "success");
  }

  handleDownloadTemplate() {
    if (this.wiredTemplateFields && this.wiredTemplateFields.error) {
      this.showToast(
        "Template unavailable",
        this.extractErrorMessage(this.wiredTemplateFields.error),
        "error"
      );
      return;
    }
    if (this.templateFields.length === 0) {
      this.showToast(
        "Template unavailable",
        "The CSV template fields are still loading or none are available to you. Please try again.",
        "warning"
      );
      return;
    }
    this.downloadCsv(
      this.templateFields.map((f) => f.label),
      [],
      "Account_Update_Template.csv"
    );
    this.showToast(
      "Template downloaded",
      "Sample update template downloaded.",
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
    // Lightning Web Security only allows Blob MIME types from a fixed allow-list and
    // does not support type parameters (e.g. ";charset=utf-8"). "text/csv" itself is
    // not on that list either, so use "application/octet-stream" — the browser still
    // saves the file correctly because the filename/extension comes from the <a download>.
    this.triggerDownload(
      new Blob([csvContent], { type: "application/octet-stream" }),
      filename
    );
  }

  // Builds a print-friendly HTML document from the field-set-driven export
  // result and invokes the browser print dialog, where the user can choose
  // "Save as PDF". Dependency-free: avoids bundling a third-party
  // PDF-generation library as a static resource. Every field label, value,
  // and their order come from result.fields — driven entirely by the
  // Account "Export Records" field set — so this method has no
  // knowledge of individual Account field API names and needs no change
  // when fields are added to or removed from that field set. The org has
  // no logo static resource configured today, so the header is text-only;
  // a company logo can be dropped in later by adding an <img> sourced from
  // a static resource here.
  //
  // Built with DOM APIs (createElement/textContent) rather than
  // document.write(), which Lightning Web Security blocks outright.
  downloadPdf(result) {
    const printWindow = window.open("", "_blank", "width=1000,height=800");
    if (!printWindow) {
      this.showToast(
        "Pop-up blocked",
        "Please allow pop-ups to export as PDF.",
        "warning"
      );
      return;
    }
    const doc = printWindow.document;
    const title = `Account Details - ${result.accountName || ""}`;
    doc.title = title;

    const style = doc.createElement("style");
    style.textContent = `
            body { font-family: Arial, sans-serif; padding: 24px; color: #1a1a1a; }
            .aie-pdf-header { border-bottom: 3px solid #16325c; padding-bottom: 12px; margin-bottom: 4px; }
            h1 { font-size: 20px; margin: 0; }
            .aie-pdf-subtitle { color: #706e6b; font-size: 12px; margin-top: 4px; margin-bottom: 20px; }
            table { border-collapse: collapse; width: 100%; margin-bottom: 6px; }
            td { border: 1px solid #ddd; padding: 6px 10px; font-size: 12px; vertical-align: top; }
            td.aie-pdf-label { width: 38%; font-weight: 600; background-color: #f6f6f6; }
            @media print { body { padding: 0; } }
        `;
    doc.head.appendChild(style);

    const header = doc.createElement("div");
    header.className = "aie-pdf-header";
    const heading = doc.createElement("h1");
    heading.textContent = title;
    header.appendChild(heading);
    doc.body.appendChild(header);

    const subtitle = doc.createElement("p");
    subtitle.className = "aie-pdf-subtitle";
    subtitle.textContent = `Generated on ${new Date().toLocaleString()}`;
    doc.body.appendChild(subtitle);

    const table = doc.createElement("table");
    const tbody = doc.createElement("tbody");
    (result.fields || []).forEach((f) => {
      const tr = doc.createElement("tr");
      const labelTd = doc.createElement("td");
      labelTd.className = "aie-pdf-label";
      labelTd.textContent = f.label;
      const valueTd = doc.createElement("td");
      valueTd.textContent = this.formatFieldValue(f.value, f.fieldType);
      tr.appendChild(labelTd);
      tr.appendChild(valueTd);
      tbody.appendChild(tr);
    });
    table.appendChild(tbody);
    doc.body.appendChild(table);

    printWindow.focus();
    // Give the print window a moment to render before printing.
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    setTimeout(() => {
      printWindow.print();
    }, 300);
  }

  formatFieldValue(value, type) {
    if (value === null || value === undefined || value === "") {
      return "—";
    }
    if (type === "boolean") {
      return value === true || value === "true" ? "Yes" : "No";
    }
    if (type === "number") {
      const num = Number(value);
      return Number.isNaN(num) ? String(value) : num.toLocaleString();
    }
    return String(value);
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

  // ---------------- Helpers ----------------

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