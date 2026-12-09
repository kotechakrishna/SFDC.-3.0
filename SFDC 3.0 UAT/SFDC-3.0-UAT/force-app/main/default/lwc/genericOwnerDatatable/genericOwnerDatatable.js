import LightningDatatable from "lightning/datatable";
import ownerSearchTemplate from "./ownerSearchType.html";

/**
 * lightning-datatable extension that adds a custom "ownerSearch" column type, rendering an
 * inline searchable "new owner" lookup (c-owner-search-cell) in every row so a new owner can be
 * assigned per-record, independent of the global "reassign all" bulk flow.
 */
export default class GenericOwnerDatatable extends LightningDatatable {
  static customTypes = {
    ownerSearch: {
      template: ownerSearchTemplate,
      typeAttributes: [
        "recordId",
        "currentOwnerName",
        "value",
        "disabled",
        "ownerType",
        "objectApiName",
        "resetKey"
      ]
    }
  };
}