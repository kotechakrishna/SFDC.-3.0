import LightningModal from "lightning/modal";
import { api, track } from "lwc";
import { updateRecord } from "lightning/uiRecordApi";
import Toast from "lightning/toast";
import getLocations from "@salesforce/apex/SapIncoLocationController.getLocations";
import ID_FIELD from "@salesforce/schema/Sales_Area__c.Id";
import LOCATION_ID_FIELD from "@salesforce/schema/Sales_Area__c.Inco_Terms_Location_ID_1__c";
import LOCATION_FIELD from "@salesforce/schema/Sales_Area__c.Incoterm_Location__c";
import { reduceError } from "c/pgpUtils";

const COLUMNS = [
  { label: "LOCNO", fieldName: "LOCNO" },
  { label: "LOCT", fieldName: "LOCT" },
  { label: "LOCDESC", fieldName: "LOCDESC" },
  { label: "PARTNER", fieldName: "PARTNER" },
  { label: "PARTNER_NAME", fieldName: "PARTNER_NAME" }
];

const SEARCH_FIELDS = COLUMNS.map((column) => column.fieldName);
const PAGE_SIZE = 1000;
const CACHE_TTL = 10 * 60 * 1000; // 10 minutes
const SEARCH_DEBOUNCE_MS = 300;

// Module-level cache: SAP returns the same data for every Sales Area (request body is always {}),
// so we cache across popup instances within the same browser session.
let cachedRows = null;
let cacheTimestamp = 0;

/**
 * "Select Inco Terms Location from SAP" popup for a Sales Area.
 * Opened by salesAreaIncoLocation (search icon next to Inco Terms Location ID 1) and by the
 * sapIncoLocationAction quick action.
 * Loads the locations live from SAP (SapIncoLocationController.getLocations), lets the user search and pick one row,
 * and on Save writes the row's LOCNO into Sales_Area__c.Inco_Terms_Location_ID_1__c and its LOCDESC into
 * Sales_Area__c.Incoterm_Location__c (skipped when LOCDESC is blank, as the field is required) via updateRecord so the
 * record page refreshes.
 *
 * open({ recordId }) resolves to { locno } when saved, otherwise to undefined (Cancel, Esc or the close button).
 */
export default class SapIncoLocationPicker extends LightningModal {
  // Sales Area record Id
  @api recordId;
  // true: Save only returns { locno, locdesc } to the opener (no updateRecord, no toast); the opener saves it
  @api selectOnly = false;

  columns = COLUMNS;
  rows = [];
  searchTerm = "";
  selectedRow;
  isLoading = false;
  isSaving = false;
  errorMessage;
  hasLoaded = false;
  @track currentPage = 1;
  _searchTimeout;

  connectedCallback() {
    this.loadLocations();
  }

  async loadLocations(forceRefresh = false) {
    // Use cached data if available and within TTL
    if (
      !forceRefresh &&
      cachedRows &&
      Date.now() - cacheTimestamp < CACHE_TTL
    ) {
      this.rows = cachedRows;
      this.currentPage = 1;
      this.hasLoaded = true;
      return;
    }
    this.isLoading = true;
    this.errorMessage = undefined;
    try {
      const result = await getLocations({ salesAreaId: this.recordId });
      // Row index as key: SAP may return the same LOCNO more than once
      this.rows = (result || []).map((row, index) => ({
        ...row,
        rowKey: String(index)
      }));
      // Update module-level cache
      cachedRows = this.rows;
      cacheTimestamp = Date.now();
    } catch (error) {
      this.rows = [];
      this.errorMessage = reduceError(error);
    } finally {
      this.isLoading = false;
      this.hasLoaded = true;
      this.currentPage = 1;
    }
  }

  get filteredRows() {
    const term = this.searchTerm.trim().toLowerCase();
    if (!term) {
      return this.rows;
    }
    return this.rows.filter((row) =>
      SEARCH_FIELDS.some((field) =>
        String(row[field] ?? "")
          .toLowerCase()
          .includes(term)
      )
    );
  }

  get paginatedRows() {
    const start = (this.currentPage - 1) * PAGE_SIZE;
    return this.filteredRows.slice(start, start + PAGE_SIZE);
  }

  get totalPages() {
    return Math.max(1, Math.ceil(this.filteredRows.length / PAGE_SIZE));
  }

  get disablePrevious() {
    return this.currentPage <= 1;
  }

  get disableNext() {
    return this.currentPage >= this.totalPages;
  }

  get pageInfo() {
    const filtered = this.filteredRows.length;
    const total = this.rows.length;
    const suffix = filtered < total ? ` of ${total}` : "";
    return `Page ${this.currentPage} of ${this.totalPages} (${filtered}${suffix} items)`;
  }

  get showPagination() {
    return this.filteredRows.length > PAGE_SIZE;
  }

  get selectedRowKeys() {
    return this.selectedRow ? [this.selectedRow.rowKey] : [];
  }

  get hasRows() {
    return this.filteredRows.length > 0;
  }

  get emptyMessage() {
    if (
      !this.hasLoaded ||
      this.isLoading ||
      this.errorMessage ||
      this.hasRows
    ) {
      return undefined;
    }
    return this.rows.length
      ? "No locations match your search."
      : "SAP returned no locations for this Sales Area.";
  }

  get showSearch() {
    return this.rows.length > 0;
  }

  get isSaveDisabled() {
    return !this.selectedRow || this.isSaving || this.isLoading;
  }

  handleSearch(event) {
    const value = event.detail.value || "";
    clearTimeout(this._searchTimeout);
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    this._searchTimeout = setTimeout(() => {
      this.searchTerm = value;
      this.currentPage = 1;
    }, SEARCH_DEBOUNCE_MS);
  }

  handlePrevious() {
    if (this.currentPage > 1) {
      this.currentPage--;
    }
  }

  handleNext() {
    if (this.currentPage < this.totalPages) {
      this.currentPage++;
    }
  }

  handleRefresh() {
    this.loadLocations(true);
  }

  handleRowSelection(event) {
    const selected = event.detail.selectedRows;
    this.selectedRow = selected && selected.length ? selected[0] : undefined;
  }

  handleCancel() {
    this.close();
  }

  async handleSave() {
    if (!this.selectedRow) {
      return;
    }
    const locno = this.selectedRow.LOCNO;
    const locdesc = (this.selectedRow.LOCDESC || "").trim();
    if (this.selectOnly) {
      this.close({ locno, locdesc });
      return;
    }
    const fields = {
      [ID_FIELD.fieldApiName]: this.recordId,
      [LOCATION_ID_FIELD.fieldApiName]: locno
    };
    // Inco Terms Location is required: keep its current value when SAP sends no description
    if (locdesc) {
      fields[LOCATION_FIELD.fieldApiName] = locdesc;
    }
    this.isSaving = true;
    this.disableClose = true;
    try {
      await updateRecord({ fields });
      Toast.show(
        {
          label: "Inco Terms Location updated",
          message: locdesc
            ? `Set to ${locno} (${locdesc}).`
            : `Set to ${locno}.`,
          variant: "success"
        },
        this
      );
      this.disableClose = false;
      this.close({ locno });
    } catch (error) {
      this.errorMessage = reduceError(error);
      this.disableClose = false;
    } finally {
      this.isSaving = false;
    }
  }
}