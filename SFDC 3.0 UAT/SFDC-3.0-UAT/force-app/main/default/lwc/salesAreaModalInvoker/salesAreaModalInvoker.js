/**
 * salesAreaModalInvoker.js
 * Hidden component on the Account record page. The New_Modal list button on the Sales Areas related list
 * reloads the Account page with ?c__openModal=true; this component then opens salesAreaModal for the Account.
 * After the modal closes it opens the new Sales Area (after Save) or returns to the Account page without the
 * URL parameter (after Cancel), replacing the history entry so Back doesn't reopen the popup.
 */
import { LightningElement, api, wire } from "lwc";
import { CurrentPageReference, NavigationMixin } from "lightning/navigation";
import SalesAreaModal from "c/salesAreaModal";

// Shared by every instance of this component. Lightning can keep a cached copy of the Account page alive
// next to the visible one, and both instances receive the same c__openModal=true page reference; this
// makes sure only one of them opens the popup.
let modalOpen = false;

export default class SalesAreaModalInvoker extends NavigationMixin(
  LightningElement
) {
  @api recordId;

  // True once the current c__openModal=true request has been handled. Reset only when the parameter leaves
  // the URL, so a page reference that fires again before the post-close navigation lands doesn't reopen the popup.
  requestHandled = false;

  @wire(CurrentPageReference)
  handlePageReference(pageRef) {
    if (pageRef?.state?.c__openModal !== "true") {
      this.requestHandled = false;
      return;
    }
    if (this.requestHandled) {
      return;
    }
    this.requestHandled = true;
    if (modalOpen) {
      // Another instance already opened the popup for this request
      return;
    }
    this.openModal();
  }

  async openModal() {
    modalOpen = true;
    let result;
    try {
      result = await SalesAreaModal.open({
        size: "medium",
        label: "New Sales Area",
        parentId: this.recordId
      });
    } finally {
      modalOpen = false;
    }
    if (result?.recordId) {
      this.navigateToRecord(result.recordId, "Sales_Area__c", {});
    } else {
      this.navigateToRecord(this.recordId, "Account", {});
    }
  }

  navigateToRecord(recordId, objectApiName, state) {
    this[NavigationMixin.Navigate](
      {
        type: "standard__recordPage",
        attributes: { recordId, objectApiName, actionName: "view" },
        state
      },
      true
    );
  }
}