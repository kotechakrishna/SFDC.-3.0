import { LightningElement, api, wire } from "lwc";
import { refreshApex } from "@salesforce/apex";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { getObjectInfo, getPicklistValues } from "lightning/uiObjectInfoApi";
import { loadStyle } from "lightning/platformResourceLoader";
import getConfiguration from "@salesforce/apex/GenericOwnerManagerController.getConfiguration";
import getRecords from "@salesforce/apex/GenericOwnerManagerController.getRecords";
import updateOwners from "@salesforce/apex/GenericOwnerManagerController.updateOwners";
import transferAccountOwners from "@salesforce/apex/GenericOwnerManagerController.transferAccountOwners";
import LEAD_OBJECT from "@salesforce/schema/Lead";
import LEAD_STATUS_FIELD from "@salesforce/schema/Lead.Status";
import LEAD_LOB_FIELD from "@salesforce/schema/Lead.LOB__c";
import GOM_MODAL_STYLES from "@salesforce/resourceUrl/GenericOwnerManagerModalStyles";
import AccountOwnerEmailConfirm from "c/accountOwnerEmailConfirm";

const DEFAULT_ICON = "standard:default";

// Row keys the Status/Line of Business filters read from each already-flattened record row -
// these must match the fieldName values configured for Lead in Owner_Manager_Config__mdt's
// Columns_Config__c (see GenericOwnerManagerController.parseColumns/flattenRecords), not the raw
// SOQL field API names, since filtering runs client-side over the rows the wire already returned.
const LEAD_STATUS_ROW_KEY = "LeadStatus";
const LEAD_LOB_ROW_KEY = "LOB";
// Row key holding each Lead's record-page url, backing the clickable Lead Name column.
const LEAD_URL_ROW_KEY = "recordUrl";

// Fixed (non-resizable) width for the New Owner column, per spec - the only column pinned to
// an explicit pixel width. Every other column is left without an initialWidth on purpose: that
// lets lightning-datatable fall back to its own default behavior of proportionally sizing
// columns to fill 100% of the available container width (the same thing a standard, unconfigured
// lightning-datatable does), rather than a fixed sum-of-pixel-widths table that either leaves
// dead whitespace on wide screens or forces a scrollbar that isn't actually needed yet.
const NEW_OWNER_COLUMN_WIDTH = 230;

// Records shown per page, for every configured object (Lead, Account, Opportunity, ...) - a
// single client-side constant since pagination itself is generic (see pagedRecords/totalPages).
// Kept at 8 so a full page fits inside the Lead/Account Quick Action modal without the modal
// body needing its own vertical scrollbar.
const PAGE_SIZE = 8;

/**
 * Generic Dynamic Record Owner Manager.
 *
 * One reusable dashboard that reassigns OwnerId in bulk for any SObject that has an
 * active Owner_Manager_Config__mdt record (Lead and Account today; Opportunity or any
 * future object can be added later purely through configuration). The object to manage
 * is selected via the `objectApiName` public property; everything else - title, icon,
 * and datatable columns - is driven by GenericOwnerManagerController.getConfiguration().
 */
export default class GenericOwnerManager extends LightningElement {
  @api objectApiName = "Lead";
  // Auto-populated by Lightning App Builder when this component sits on a Record Page -
  // the current record's Id, used server-side to narrow results (e.g. Branch Accounts
  // related to the current Entity Account) via the object's configured relationship field.
  // Defaults to null (not left undefined): the getRecords @wire below is reactive on this
  // field, and the LWC wire service never invokes a wire while any of its reactive
  // parameters is undefined - leaving it undefined here would silently stop getRecords
  // from ever running on any page that isn't a Record Page (Tab/App Page placements).
  @api recordId = null;

  config;
  // Computed once when config arrives (see wiredConfig), not a getter: lightning-datatable
  // treats any new `columns` array reference as "the columns changed" and fully rebuilds every
  // cell, including custom-type ones - an expensive, visibly-flickering rebuild that would
  // happen on every unrelated re-render if this were recomputed each time instead.
  datatableColumns = [];
  records = [];
  selectedRowIds = [];
  sortedBy;
  sortedDirection = "asc";

  isConfigLoading = true;
  isRecordsLoading = true;
  isSaving = false;
  configError;

  // Client-side pagination over the already-fetched `records` — no extra Apex calls when
  // paging. selectedRowIds/rowOwnerAssignments are keyed by record Id and span the full
  // `records` list, not just the current page, so selections and staged owner picks survive
  // a page change untouched (see handleRowSelection below for how selection merges back in).
  pageSize = PAGE_SIZE;
  currentPage = 1;

  // Client-side record search, also over the already-fetched `records` - filters on
  // config.nameFieldName (see filteredRecords), which the Apex config resolves per-object, so
  // this box works for any configured object with no Lead/Account-specific code here.
  searchTerm = "";

  // "User" or "Queue" - governs only the Current Owner lookup (see userSearchInput's
  // ownerType prop and searchOwners Apex). New Owner - both the global lookup and the
  // row-level inline picker - always searches active Users regardless of this value: records
  // are commonly pulled off a queue and handed to a person, never reassigned to another queue,
  // so New Owner is intentionally not tied to this toggle (see newOwnerType below).
  ownerType = "User";

  // Fixed at "User" - see the comment on ownerType above for why New Owner never follows the
  // Current Owner Type toggle.
  newOwnerType = "User";

  // Per-row inline owner reassignment override: recordId -> { newOwnerId, newOwnerName }.
  // Populated by the ownerSearch custom datatable column when a row's owner is explicitly
  // changed. Only holds entries that differ from the global New Owner default - see
  // pagedRecords for how a row without an entry here falls back to selectedOwnerId/Name.
  rowOwnerAssignments = {};

  // Bumped by resetSelections() and stamped onto every row (ownerResetKey, see pagedRecords). The
  // row-level c-owner-search-cell keys its lightning-record-picker on it, so a reset rebuilds
  // every row picker empty - lightning-record-picker does not reliably drop a displayed
  // selection just because its `value` changes to empty.
  ownerResetKey = 0;

  selectedOwnerId;
  selectedOwnerName = "";

  // "Current Owner" record filter: which owner's records to show. Available for every object -
  // when set, it always overrides that object's configured default scope (see getRecords'
  // filterOwnerId precedence); for objects whose scope requires picking one first (see
  // requiresOwnerSelectionFirst) no records show at all until it's set. Must default to null,
  // not undefined - see the comment on recordId above; getRecords is also reactive on this.
  filterOwnerId = null;
  filterOwnerName = "";

  // Lead-only additional filters (see showLeadFilters) - both client-side over the already-
  // fetched `records`, exactly like searchTerm, so they compose with Current Owner (server-side)
  // and with each other as plain AND logic (see filteredRecords). '' means "no filter applied".
  statusFilter = "";
  lobFilter = "";
  leadRecordTypeId;
  statusOptions = [];
  lobOptions = [];

  // Account-only "Related Records / Transfer Options" checkboxes (see showAccountTransferOptions),
  // mirroring standard Salesforce's Change Account Owner screen. All default to unchecked/false -
  // when unchecked, the corresponding related records are left completely untouched. Applied
  // identically for individual and bulk reassignment: each selected Account's related records
  // always receive that same Account's own effective new owner (see effectiveOwnerId), never a
  // single hardcoded owner.
  transferOpenOpportunities = false;
  transferClosedOpportunities = false;
  transferOpenCases = false;
  transferAllCases = false;
  transferContacts = false;
  keepAccountTeam = false;
  keepOpportunityTeam = false;

  wiredRecordsResult;

  // ---------------- Lifecycle ----------------

  // Widens the Quick Action modal this component is opened in. The stylesheet's rules are
  // scoped to `.slds-modal__container:has(c-generic-owner-manager)`, so it is safe to load
  // unconditionally: it only ever matches the modal that contains this component, never other
  // modals, and is a no-op on Tab/App/Record pages. That avoids having to probe the document
  // for the modal chrome (which LWC forbids - @lwc/lwc/no-document-query). loadStyle()
  // de-duplicates by URL, so re-connecting never injects the stylesheet twice.
  connectedCallback() {
    loadStyle(this, GOM_MODAL_STYLES).catch((error) => {
      // Widening the modal is a visual enhancement, not core functionality - a failed load
      // (e.g. static resource not deployed) should never block or break the component.
      console.error(
        "[GOM genericOwnerManager] Failed to load modal width stylesheet",
        error
      );
    });
  }

  // ---------------- Wires ----------------

  // Only used to resolve a recordTypeId for the two getPicklistValues wires below - Lead's own
  // data is otherwise untouched by this. Wiring unconditionally (not gated on objectApiName) is
  // harmless: it's a single, cheap, cacheable describe call, and keeps the two picklist wires
  // below simple reactive chains instead of imperative Apex calls gated by object type.
  @wire(getObjectInfo, { objectApiName: LEAD_OBJECT })
  wiredLeadObjectInfo({ data }) {
    if (data) {
      this.leadRecordTypeId = data.defaultRecordTypeId;
    }
  }

  @wire(getPicklistValues, {
    recordTypeId: "$leadRecordTypeId",
    fieldApiName: LEAD_STATUS_FIELD
  })
  wiredStatusPicklist({ data }) {
    this.statusOptions = this.buildFilterOptions(data, "All Statuses");
  }

  @wire(getPicklistValues, {
    recordTypeId: "$leadRecordTypeId",
    fieldApiName: LEAD_LOB_FIELD
  })
  wiredLobPicklist({ data }) {
    this.lobOptions = this.buildFilterOptions(data, "All Lines of Business");
  }

  // Shared by both picklist wires: a leading "All ..." option (value '') to represent "no
  // filter applied", followed by the field's actual configured values - never a hardcoded guess.
  buildFilterOptions(picklistData, allLabel) {
    const values = (picklistData && picklistData.values) || [];
    return [
      { label: allLabel, value: "" },
      ...values.map((v) => ({ label: v.label, value: v.value }))
    ];
  }

  @wire(getConfiguration, { objectApiName: "$objectApiName" })
  wiredConfig({ data, error }) {
    this.isConfigLoading = false;
    if (data) {
      this.config = data;
      this.configError = undefined;
      this.datatableColumns = this.buildDatatableColumns(data);
    } else if (error) {
      this.config = undefined;
      this.datatableColumns = [];
      this.configError = this.reduceError(error);
    }
  }

  @wire(getRecords, {
    objectApiName: "$objectApiName",
    recordId: "$recordId",
    filterOwnerId: "$filterOwnerId"
  })
  wiredRecords(result) {
    console.log("wiredRecords result=", JSON.stringify(result));
    this.wiredRecordsResult = result;
    const { data, error } = result;
    this.isRecordsLoading = false;
    if (data) {
      this.records = data;
      // A fresh record set (initial load, owner-filter change, or post-Save refresh)
      // always starts back at page 1 - any prior page number may no longer be valid. No
      // rows are selected by default here - see handleNewOwnerSelect, which is what
      // actually selects rows, only once a Global New Owner has been chosen.
      this.currentPage = 1;
    } else if (error) {
      this.records = [];
      this.showToast("Error", this.reduceError(error), "error");
    }
  }

  // ---------------- Header / state getters ----------------

  get isLoading() {
    return this.isConfigLoading || this.isRecordsLoading || this.isSaving;
  }

  get hasConfig() {
    return !!this.config;
  }

  get pageTitle() {
    return this.config ? this.config.pageTitle : "Owner Manager";
  }

  get iconName() {
    return this.config ? this.config.iconName : DEFAULT_ICON;
  }

  get objectLabelPlural() {
    return this.config ? this.config.objectLabelPlural : "Records";
  }

  // ---------------- Owner Type ----------------

  get ownerTypeOptions() {
    // Account does not support Queue ownership - only User. Every other object keeps both.
    if (this.objectApiName === "Account") {
      return [{ label: "User", value: "User" }];
    }
    return [
      { label: "User", value: "User" },
      { label: "Queue", value: "Queue" }
    ];
  }

  get ownerSearchPlaceholder() {
    return this.ownerType === "Queue"
      ? "Search for a queue..."
      : "Search for an active user...";
  }

  get newOwnerSearchPlaceholder() {
    return "Search for an active user...";
  }

  buildDatatableColumns(config) {
    if (!config || !config.columns) {
      return [];
    }
    const configuredColumns = config.columns.map((col) => {
      // Lead only: the Name column renders as a link that opens the Lead record in a new
      // tab. The url lives in the row's recordUrl key (see pagedRecords); the displayed
      // text is still the Lead's Name.
      if (this.objectApiName === "Lead" && col.fieldName === "Name") {
        return {
          label: col.label,
          fieldName: LEAD_URL_ROW_KEY,
          type: "url",
          sortable: col.sortable !== false,
          wrapText: false,
          typeAttributes: { label: { fieldName: "Name" }, target: "_blank" }
        };
      }
      return {
        label: col.label,
        fieldName: col.fieldName,
        type: col.type || "text",
        sortable: col.sortable !== false,
        wrapText: false
      };
    });
    return [
      ...configuredColumns,
      {
        label: "New Owner",
        fieldName: "Id",
        type: "ownerSearch",
        sortable: false,
        wrapText: false,
        initialWidth: NEW_OWNER_COLUMN_WIDTH,
        resizable: false,
        typeAttributes: {
          recordId: { fieldName: "Id" },
          currentOwnerName: { fieldName: "OwnerName" },
          value: { fieldName: "pendingOwnerId" },
          ownerType: { fieldName: "rowOwnerType" },
          objectApiName: { fieldName: "rowObjectApiName" },
          resetKey: { fieldName: "ownerResetKey" }
        }
      }
    ];
  }

  // ---------------- Record / selection getters ----------------

  // True only for objects whose config uses the BKR-style "pick a current owner first" flow
  // (Filter_Scope__c = SelectedOwner) with no record-page context (recordId) to instead scope
  // by relationship - these show no records at all until a Current Owner is picked. Every
  // other object shows its normal default-scope records until a Current Owner is picked, at
  // which point picking one narrows down to just that owner too (see getRecords' filterOwnerId
  // precedence) - the Current Owner control itself is always visible for every object, this
  // flag only gates the "nothing shows yet" empty-state prompt.
  get requiresOwnerSelectionFirst() {
    return !!(
      this.config &&
      this.config.requiresOwnerSelection &&
      !this.recordId
    );
  }

  get showSelectOwnerPrompt() {
    return this.requiresOwnerSelectionFirst && !this.filterOwnerId;
  }

  // ---------------- Search getters ----------------

  // The field key to filter on, resolved server-side by GenericOwnerManagerController from
  // Owner_Manager_Config__mdt.Name_Field__c (defaulting to "Name") - this is the only thing
  // that changes per object, and it comes entirely from configuration, not code.
  get nameFieldKey() {
    return (this.config && this.config.nameFieldName) || "Name";
  }

  get isSearchActive() {
    return this.searchTerm.trim().length > 0;
  }

  get searchPlaceholder() {
    return this.config
      ? `Search by ${this.config.objectLabel} Name...`
      : "Search...";
  }

  // Lead-only: shows/hides the Status and Line of Business filter controls. Gated on
  // objectApiName, not on any config flag, since these two filters are specific to Lead's own
  // fields (Lead_Status__c/LOB__c) and have no meaning for Account/Opportunity.
  get showLeadFilters() {
    return this.objectApiName === "Lead";
  }

  handleStatusFilterChange(event) {
    this.statusFilter = event.detail.value;
    this.currentPage = 1;
  }

  handleLobFilterChange(event) {
    this.lobFilter = event.detail.value;
    this.currentPage = 1;
  }

  // ---------------- Account: Related Records / Transfer Options ----------------

  // Account-only, same gating as showLeadFilters is Lead-only - these checkboxes have no
  // meaning for Lead/Opportunity and must never render or affect them.
  get showAccountTransferOptions() {
    return this.objectApiName === "Account";
  }

  // Transfer All Cases takes precedence over Transfer Open Cases (see Apex
  // transferRelatedCases) - disabling Open Cases' checkbox once All Cases is checked keeps the
  // UI from implying both are independently in effect.
  get openCasesDisabled() {
    return this.transferAllCases;
  }

  handleTransferOptionChange(event) {
    const { option } = event.target.dataset;
    const checked = event.target.checked;
    this[option] = checked;
    if (option === "transferAllCases" && checked) {
      this.transferOpenCases = false;
    }
  }

  // "Select All Options" is derived, never stored, so it always matches the individual
  // checkboxes: unchecking any option unchecks it, and checking every option checks it.
  // Transfer Open Cases is not part of "all": Transfer All Cases supersedes it (and disables
  // its checkbox), so the full set is every option with All Cases instead of Open Cases.
  get allTransferOptionsSelected() {
    return (
      this.transferOpenOpportunities &&
      this.transferClosedOpportunities &&
      this.keepOpportunityTeam &&
      this.transferAllCases &&
      this.transferContacts &&
      this.keepAccountTeam
    );
  }

  // Sets the same fields the individual checkboxes set, so handleSave sends exactly what is
  // shown to transferAccountOwners.
  handleSelectAllTransferOptions(event) {
    const checked = event.target.checked;
    this.transferOpenOpportunities = checked;
    this.transferClosedOpportunities = checked;
    this.keepOpportunityTeam = checked;
    this.transferAllCases = checked;
    this.transferContacts = checked;
    this.keepAccountTeam = checked;
    this.transferOpenCases = false;
  }

  // Client-side filter over the full, already-fetched `records` - no extra Apex call when
  // searching or when Status/Line of Business change. Every active filter (Status, Line of
  // Business, Search) is applied together as AND logic, on top of whatever Current Owner already
  // narrowed server-side - clearing any one of them simply drops that filter from the chain, it
  // never affects the others. Selections (selectedRowIds/rowOwnerAssignments) are untouched by
  // any of this filtering, so records selected before stay selected even while hidden by it.
  get filteredRecords() {
    let result = this.records;

    if (this.showLeadFilters && this.statusFilter) {
      result = result.filter(
        (row) => row[LEAD_STATUS_ROW_KEY] === this.statusFilter
      );
    }
    if (this.showLeadFilters && this.lobFilter) {
      result = result.filter((row) => row[LEAD_LOB_ROW_KEY] === this.lobFilter);
    }
    if (this.isSearchActive) {
      const term = this.searchTerm.trim().toLowerCase();
      const nameKey = this.nameFieldKey;
      result = result.filter((row) => {
        const value = row[nameKey];
        return value != null && String(value).toLowerCase().includes(term);
      });
    }
    return result;
  }

  // ---------------- Record / selection getters ----------------

  get hasVisibleRecords() {
    return this.filteredRecords.length > 0;
  }

  get hasNoVisibleRecords() {
    return (
      !this.isRecordsLoading &&
      this.filteredRecords.length === 0 &&
      !this.showSelectOwnerPrompt
    );
  }

  get visibleRecordCount() {
    return this.filteredRecords.length;
  }

  // ---------------- Pagination getters ----------------

  // Paged and filtered are both derived from `records`, so pagination and search compose
  // correctly: paging always operates on whatever the current search has narrowed down to.
  get totalPages() {
    return Math.max(1, Math.ceil(this.filteredRecords.length / this.pageSize));
  }

  // lightning-datatable only re-derives its checkbox state from `selected-rows` when the value
  // it's given is a new reference - navigating pages re-renders the template (new `pagedRecords`
  // array) without ever reassigning `selectedRowIds` itself, so a plain pass-through of that
  // field can go stale from the datatable's point of view even though the underlying state
  // (the actual single source of truth) never changed. Returning a fresh copy here every time
  // forces the datatable to always re-apply the real selection to whichever page is on screen.
  get selectedRowIdsForDatatable() {
    return [...this.selectedRowIds];
  }

  // Stamps per-row state onto each row so the ownerSearch datatable column's typeAttributes
  // (bound by fieldName, not a fixed value) can reflect it - this only changes the `data`
  // passed to c-generic-owner-datatable, never `columns` itself, so it doesn't trigger the
  // full column rebuild described above.
  //
  // pendingOwnerId falls back to the global New Owner (selectedOwnerId) whenever a row has no
  // explicit override in rowOwnerAssignments - this is what makes the global New Owner act as
  // each visible row's default before a row is customized.
  //
  // rowOwnerType is always "User" (newOwnerType), never this.ownerType - the row-level New
  // Owner picker follows the same rule as the global New Owner lookup: it always searches
  // active Users regardless of what Current Owner Type is selected.
  get pagedRecords() {
    const start = (this.currentPage - 1) * this.pageSize;
    return this.filteredRecords
      .slice(start, start + this.pageSize)
      .map((row) => {
        const override = this.rowOwnerAssignments[row.Id];
        return {
          ...row,
          pendingOwnerId: override
            ? override.newOwnerId
            : this.selectedOwnerId || "",
          rowOwnerType: this.newOwnerType,
          rowObjectApiName: this.objectApiName,
          ownerResetKey: this.ownerResetKey,
          [LEAD_URL_ROW_KEY]: `/lightning/r/${this.objectApiName}/${row.Id}/view`
        };
      });
  }

  get showPagination() {
    return this.filteredRecords.length > this.pageSize;
  }

  get isFirstPage() {
    return this.currentPage <= 1;
  }

  get isLastPage() {
    return this.currentPage >= this.totalPages;
  }

  get paginationInfo() {
    return `Page ${this.currentPage} of ${this.totalPages}`;
  }

  get emptyStateHeading() {
    return this.isSearchActive ? "No Records Found" : "No records found";
  }

  get emptyStateMessage() {
    if (this.isSearchActive) {
      return `No records match "${this.searchTerm.trim()}". Try a different search term or clear the search box.`;
    }
    if (!this.config) {
      return "No records available.";
    }
    if (this.filterOwnerId) {
      return `${this.filterOwnerName} owns no ${this.config.objectLabelPlural} records.`;
    }
    return `There are no ${this.config.objectLabelPlural} records available for you to manage.`;
  }

  // Every selected row needs an effective owner - either its own row-level override, or
  // (absent one) the global New Owner default - before Save can run; see effectiveOwnerId and
  // pagedRecords' pendingOwnerId, which uses the same fallback.
  get isSaveDisabled() {
    if (this.isLoading || this.selectedRowIds.length === 0) {
      return true;
    }
    return this.selectedRowIds.some(
      (recordId) => !this.effectiveOwnerId(recordId)
    );
  }

  effectiveOwnerId(recordId) {
    const override = this.rowOwnerAssignments[recordId];
    return override ? override.newOwnerId : this.selectedOwnerId;
  }

  // ---------------- Datatable events ----------------

  handleRowSelection(event) {
    // The datatable only knows about the current page's rows (that's all it was given as
    // `data`), so its rowselection event only ever reports selection state for rows on this
    // page. Replacing the whole `selectedRowIds` with just that would wipe out selections
    // made on other pages - instead, keep whatever was selected on other pages untouched and
    // only replace this page's slice with what the event reports.
    const selectedOnPage = event.detail.selectedRows.map((row) => row.Id);
    this.applySelectedRowIds(selectedOnPage);
  }

  // Shared by handleRowSelection (event-driven) and syncSelectedRowIdsFromDatatable
  // (read-driven, right before Save): given the set of ids checked on whichever page is
  // currently rendered, merges it with whatever was already selected on other pages.
  // Staged per-row owner picks (rowOwnerAssignments) are kept even for unchecked rows, so a
  // row's New Owner can be chosen before or after ticking its checkbox - Save and
  // isSaveDisabled only ever look at checked rows, so a pick on an unchecked row is never saved.
  applySelectedRowIds(selectedOnPage) {
    const pageIds = new Set(this.pagedRecords.map((row) => row.Id));
    const carriedOver = this.selectedRowIds.filter((id) => !pageIds.has(id));
    this.selectedRowIds = [...carriedOver, ...selectedOnPage];
  }

  // Re-reads the datatable's actual checkbox state for the currently rendered page straight
  // from the live component, rather than trusting whatever selectedRowIds already holds - a
  // last-moment safeguard so Save can never build its update list from a stale selection (e.g.
  // a row unchecked without selectedRowIds having caught up yet). Rows on other pages are
  // untouched, same as applySelectedRowIds always does.
  syncSelectedRowIdsFromDatatable() {
    const datatable = this.refs.datatable;
    if (!datatable) {
      return;
    }
    const selectedOnPage = datatable.getSelectedRows().map((row) => row.Id);
    this.applySelectedRowIds(selectedOnPage);
  }

  handleRowOwnerChange(event) {
    console.log(
      "[GOM genericOwnerManager] handleRowOwnerChange event.detail=",
      JSON.stringify(event.detail)
    );
    const { recordId, newOwnerId, newOwnerName } = event.detail;
    console.log(
      "[GOM genericOwnerManager] handleRowOwnerChange recordId=",
      recordId,
      "newOwnerId=",
      newOwnerId,
      "newOwnerName=",
      newOwnerName
    );
    // A row's New Owner can be picked whether or not its checkbox is ticked yet - the pick is
    // staged here and takes effect once the row is checked (see applySelectedRowIds).
    const updated = { ...this.rowOwnerAssignments };
    if (newOwnerId) {
      updated[recordId] = { newOwnerId, newOwnerName };
    } else {
      delete updated[recordId];
    }
    this.rowOwnerAssignments = updated;
    console.log(
      "[GOM genericOwnerManager] rowOwnerAssignments now=",
      JSON.stringify(this.rowOwnerAssignments)
    );
  }

  handleSort(event) {
    const { fieldName, sortDirection } = event.detail;
    // The Lead Name link column is keyed on its url, but should sort by the displayed Name.
    const sortKey = fieldName === LEAD_URL_ROW_KEY ? "Name" : fieldName;
    const cloned = [...this.records];
    cloned.sort((a, b) => {
      const valA = a[sortKey] == null ? "" : a[sortKey];
      const valB = b[sortKey] == null ? "" : b[sortKey];
      if (valA > valB) {
        return 1;
      }
      return valA < valB ? -1 : 0;
    });
    this.records = sortDirection === "asc" ? cloned : cloned.reverse();
    this.sortedBy = fieldName;
    this.sortedDirection = sortDirection;
  }

  // ---------------- Search ----------------

  // Filtering never touches selectedRowIds/rowOwnerAssignments - only which rows are visible
  // changes, so previously selected records (on this page or any other) stay selected even
  // while hidden by the search. Only the page number resets, since the filtered result count
  // may no longer fit the page the user was on.
  handleSearchChange(event) {
    this.searchTerm = event.target.value || "";
    this.currentPage = 1;
  }

  // ---------------- Pagination ----------------

  handlePreviousPage() {
    if (this.currentPage > 1) {
      this.currentPage -= 1;
    }
  }

  handleNextPage() {
    if (this.currentPage < this.totalPages) {
      this.currentPage += 1;
    }
  }

  // ---------------- Owner Type / owner lookups ----------------

  // Switching between User and Queue invalidates every in-progress selection: the current
  // owner filter, the new owner default, row-level overrides, and row selection all pertain
  // to whichever owner type was active when they were made.
  handleOwnerTypeChange(event) {
    const newOwnerType = event.detail.value;
    if (newOwnerType === this.ownerType) {
      return;
    }
    this.ownerType = newOwnerType;
    this.resetOwnerFilter();
    this.resetSelections();
    this.currentPage = 1;
  }

  handleNewOwnerSelect(event) {
    const { ownerId, ownerName } = event.detail;
    this.selectedOwnerId = ownerId || undefined;
    this.selectedOwnerName = ownerName || "";
    // No rows are selected by default - as soon as a Global New Owner is chosen, every row in
    // the current filtered dataset is auto-checked, across every page (users can still uncheck
    // ones they don't want reassigned, or customize each row's New Owner before Save).
    // Clearing the New Owner returns to that same "nothing selected yet" default.
    this.selectedRowIds = this.selectedOwnerId
      ? this.filteredRecords.map((row) => row.Id)
      : [];
  }

  // BKR-style: switching whose records are shown invalidates any in-progress reassignment
  // selections, since the underlying record set is about to change.
  handleFilterOwnerSelect(event) {
    const { ownerId, ownerName } = event.detail;
    // Must be null, never undefined - see the recordId field comment: an undefined
    // reactive @wire parameter silently stops getRecords from running at all.
    this.filterOwnerId = ownerId || null;
    this.filterOwnerName = ownerName || "";
    this.selectedRowIds = [];
    this.rowOwnerAssignments = {};
    this.currentPage = 1;
    this.clearNewOwnerInput();
  }

  clearNewOwnerInput() {
    this.selectedOwnerId = undefined;
    this.selectedOwnerName = "";
    const input = this.refs.newOwnerInput;
    if (input) {
      input.clear();
    }
  }

  // ---------------- Save / Clear ----------------

  // Clear only undoes the in-progress reassignment: unchecks every row (and so the header
  // select-all), drops every row-level New Owner override, and clears the global New Owner
  // lookup - which, since each row's pendingOwnerId falls back to that global value, also
  // empties every row's New Owner picker. Current Owner Type/Current Owner/Status/Line of
  // Business filters, the search box, the loaded records and the current page stay as they are.
  handleClear() {
    this.resetSelections();
  }

  resetSelections() {
    this.selectedRowIds = [];
    this.rowOwnerAssignments = {};
    this.ownerResetKey += 1;
    this.clearNewOwnerInput();
  }

  // Mirrors BKR's resetComponent(), which returns to "pick a current owner" (step 1) after
  // a successful reassignment.
  resetOwnerFilter() {
    this.filterOwnerId = null;
    this.filterOwnerName = "";
    const input = this.refs.filterOwnerInput;
    if (input) {
      input.clear();
    }
  }

  async handleSave() {
    // Build the update list from whatever is actually checked right now, not from
    // whatever selectedRowIds/rowOwnerAssignments happened to be populated with earlier.
    this.syncSelectedRowIdsFromDatatable();

    if (!this.selectedRowIds.length) {
      this.showToast(
        "Warning",
        "Please select at least one record.",
        "warning"
      );
      return;
    }

    // Each selected record uses its own row-level override when set, falling back to the
    // global New Owner default otherwise (see effectiveOwnerId) - so different records can
    // end up assigned to different owners.
    const missingOwner = this.selectedRowIds.some(
      (recordId) => !this.effectiveOwnerId(recordId)
    );
    if (missingOwner) {
      this.showToast(
        "Warning",
        "Select a new owner for every selected record before saving.",
        "warning"
      );
      return;
    }
    const assignments = this.selectedRowIds.map((recordId) => ({
      recordId,
      newOwnerId: this.effectiveOwnerId(recordId)
    }));

    console.log(
      "[GOM genericOwnerManager] handleSave assignments=",
      JSON.stringify(assignments)
    );
    assignments.forEach((a, i) =>
      console.log(
        `[GOM genericOwnerManager] assignment[${i}] recordId=${a.recordId} newOwnerId=${a.newOwnerId}`
      )
    );
    const recordCount = assignments.length;
    console.log(
      "handleSave objectApiName=",
      this.objectApiName,
      "assignments=",
      JSON.stringify(assignments)
    );

    // Account-only: this is where the "send an email notification?" confirmation must
    // appear - BEFORE any DML runs. Yes -> save + send email, No -> save without email,
    // dismissing the popup without choosing (backdrop/Esc/close) -> save nothing at all,
    // leaving the user on the current screen with their selections intact. Every other
    // object (Lead, Opportunity, ...) saves exactly as before via updateOwners, no prompt.
    let sendNotificationEmail = false;
    if (this.objectApiName === "Account") {
      const confirmed = await AccountOwnerEmailConfirm.open({ size: "small" });
      if (confirmed !== true && confirmed !== false) {
        return;
      }
      sendNotificationEmail = confirmed;
    }

    this.isSaving = true;

    // Account-only: also transfers related Opportunities/Cases/Contacts and/or clears
    // Account/Opportunity team members per the checked "Related Records / Transfer Options".
    // The notification email (when confirmed above) is sent as part of this same operation,
    // bulk-safe, via the existing AccountOwnerChangeNotifier.
    const savePromise =
      this.objectApiName === "Account"
        ? transferAccountOwners({
            assignmentsJson: JSON.stringify(assignments),
            optionsJson: JSON.stringify({
              transferOpenOpportunities: this.transferOpenOpportunities,
              transferClosedOpportunities: this.transferClosedOpportunities,
              transferOpenCases: this.transferOpenCases,
              transferAllCases: this.transferAllCases,
              transferContacts: this.transferContacts,
              keepAccountTeam: this.keepAccountTeam,
              keepOpportunityTeam: this.keepOpportunityTeam,
              sendNotificationEmail: sendNotificationEmail
            })
          })
        : updateOwners({
            objectApiName: this.objectApiName,
            assignmentsJson: JSON.stringify(assignments),
            sendEmail: false
          });

    savePromise
      .then((result) => {
        // updateOwners saves each record independently (allOrNone=false server-side) and
        // never throws for a row-level failure - only for it (e.g. a genuinely Converted
        // Lead Salesforce categorically refuses to update) reports it back in
        // failureMessages, so the records that DID succeed are never lost along with the
        // ones that didn't. successCount/failureMessages drive which toast variant is shown.
        if (result.failureMessages.length > 0) {
          const successPrefix =
            result.successCount > 0
              ? `${result.successCount} of ${recordCount} record(s) reassigned successfully. `
              : "";
          this.showToast(
            result.successCount > 0 ? "Warning" : "Error",
            `${successPrefix}The following record(s) could not be updated: ${result.failureMessages.join("; ")}`,
            result.successCount > 0 ? "warning" : "error"
          );
        } else {
          this.showToast(
            "Success",
            `Owner updated successfully for ${recordCount} record(s).`,
            "success"
          );
        }
        this.resetSelections();
        // Keep the Current Owner filter as-is and just reload through it - this is what
        // makes just-reassigned records (which no longer belong to that owner) disappear
        // from the table immediately, without the user having to click Refresh manually.
        this.isRecordsLoading = true;
        return refreshApex(this.wiredRecordsResult);
      })
      .catch((error) => {
        // Only genuine request-level failures reach here now (invalid input, nothing
        // selected, an unexpected server error) - nothing has been written to the database
        // yet at that point, so there's nothing to refresh.
        this.showToast("Error", this.reduceError(error), "error");
      })
      .finally(() => {
        this.isSaving = false;
      });
  }

  // ---------------- Utilities ----------------

  showToast(title, message, variant) {
    this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
  }

  reduceError(error) {
    if (error && error.body && error.body.message) {
      return error.body.message;
    }
    return "An unknown error occurred.";
  }
}