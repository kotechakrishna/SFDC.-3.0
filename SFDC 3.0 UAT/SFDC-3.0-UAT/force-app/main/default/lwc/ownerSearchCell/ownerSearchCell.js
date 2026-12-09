import { LightningElement, api } from "lwc";

const OWNER_TYPE_QUEUE = "Queue";

/**
 * Inline "new owner" cell rendered inside a single lightning-datatable row via the
 * genericOwnerDatatable custom column type. Uses lightning-record-picker (a standard base
 * component, same lightning-base-combobox family as lightning-combobox) so its dropdown
 * positions reliably inside Quick Action modals, while still being a real searchable lookup -
 * typing filters by Name via the standard Lightning search, unlike lightning-combobox which has
 * no built-in type-to-filter behavior.
 * Fires "ownerchange" (bubbles, composed) with { recordId, newOwnerId, newOwnerName } whenever
 * the row's pending owner is set or cleared.
 *
 * ownerType switches the picker between active Users and Queues (Group records with
 * Type="Queue"). Unlike the top-level Current Owner/New Owner lookups (userSearchInput, backed
 * by GenericOwnerManagerController.searchOwners), the Queue filter here is scoped only to
 * Type="Queue" - lightning-record-picker's declarative `filter` can't express a join against
 * QueueSobject, so it can't be narrowed to just the queues applicable to objectApiName the way
 * the Apex-backed search can. This is an accepted, narrower fallback for the row-level picker.
 */
export default class OwnerSearchCell extends LightningElement {
  @api recordId;
  @api currentOwnerName = "";
  @api value;
  @api disabled = false;
  @api ownerType = "User";
  @api objectApiName;
  // Changes whenever the parent resets every row's pending owner (genericOwnerManager's Clear).
  // Used as the picker's key (see pickerKeys) so the picker is recreated empty, rather than
  // trusting lightning-record-picker to drop its displayed selection when `value` goes empty.
  @api resetKey;

  get pickerKeys() {
    return [`picker-${this.resetKey == null ? 0 : this.resetKey}`];
  }

  // lightning-record-picker expects a record Id or null; never hand it an empty string.
  get pickerValue() {
    return this.value || null;
  }

  get isQueueType() {
    return this.ownerType === OWNER_TYPE_QUEUE;
  }

  get pickerObjectApiName() {
    return this.isQueueType ? "Group" : "User";
  }

  get pickerFilter() {
    return this.isQueueType
      ? { criteria: [{ fieldPath: "Type", operator: "eq", value: "Queue" }] }
      : { criteria: [{ fieldPath: "IsActive", operator: "eq", value: true }] };
  }

  get placeholderText() {
    if (this.currentOwnerName) {
      return `Current: ${this.currentOwnerName}`;
    }
    return this.isQueueType ? "Search queues..." : "Search active users...";
  }

  handleChange(event) {
    const newOwnerId = event.detail.recordId || null;
    const record = event.detail.record;
    const newOwnerName =
      record && record.fields && record.fields.Name
        ? record.fields.Name.value
        : null;
    this.dispatchEvent(
      new CustomEvent("ownerchange", {
        bubbles: true,
        composed: true,
        detail: { recordId: this.recordId, newOwnerId, newOwnerName }
      })
    );
  }
}