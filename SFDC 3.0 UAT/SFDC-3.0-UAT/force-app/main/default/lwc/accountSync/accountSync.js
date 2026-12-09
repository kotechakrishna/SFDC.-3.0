import { LightningElement, track, wire } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { CurrentPageReference, NavigationMixin } from "lightning/navigation";
import { CloseActionScreenEvent } from "lightning/actions";
import postDataToSAPAccount from "@salesforce/apex/SAPIntegration.postDataToSAPAccount";
import getSyncProblems from "@salesforce/apex/AccountSapSyncCheck.getSyncProblems";
import getParentId from "@salesforce/apex/AccountSapSyncCheck.getParentId";

// AccountSapSyncCheck parent line: "Parent Account (...): Sync the Parent Account first. Go to <parent name>"
const PARENT_FIELD = "Parent Account";
const PARENT_GO_TO = " Go to ";

export default class QuoteProcessor extends NavigationMixin(LightningElement) {
  @track recordId = ""; // Holds the record ID passed from the page
  @track showSpinner = false; // Controls spinner visibility
  @track resultData = ""; // Stores the response data from Apex
  @track errorMessage = ""; // Stores error messages, if any
  @track syncProblems = []; // acc-52: fields to fix before the Account can be sent to SAP
  parentId = null; // Branch's parent Account, for the "Go to <parent name>" link

  @wire(CurrentPageReference)
  pageRef;

  get hasSyncProblems() {
    return this.syncProblems.length > 0;
  }

  get cardTitle() {
    return "Account Sync";
  }

  get cardIcon() {
    return this.hasSyncProblems ? "utility:error" : "action:preview";
  }

  get problemCountText() {
    return this.syncProblems.length === 1
      ? "issue"
      : `${this.syncProblems.length} issues`;
  }

  // "Field (Section): what is wrong. What to do." -> bold field part + detail
  // Parent Account line: the parent name after "Go to" becomes a link to the parent Account
  get problemItems() {
    return this.syncProblems.map((problem, index) => {
      let text = problem;
      let linkId = null;
      let linkLabel = null;
      const goTo = problem.indexOf(PARENT_GO_TO);
      if (this.parentId && problem.startsWith(PARENT_FIELD) && goTo > 0) {
        text = problem.substring(0, goTo + PARENT_GO_TO.length);
        linkId = this.parentId;
        linkLabel = problem.substring(goTo + PARENT_GO_TO.length);
      }
      const split = text.indexOf(": ");
      return {
        key: `p${index}`,
        field: split > 0 ? text.substring(0, split) : "",
        detail: split > 0 ? text.substring(split) : text,
        linkId,
        linkLabel,
        linkUrl: linkId ? `/lightning/r/Account/${linkId}/view` : null
      };
    });
  }

  // Opens the linked record (parent Account) and closes the Account Sync popup
  handleProblemLink(event) {
    event.preventDefault();
    const recordId = event.currentTarget.dataset.id;
    this.dispatchEvent(new CloseActionScreenEvent());
    this[NavigationMixin.Navigate]({
      type: "standard__recordPage",
      attributes: {
        recordId,
        objectApiName: "Account",
        actionName: "view"
      }
    });
  }

  connectedCallback() {
    // Get the record ID from the page reference state
    this.recordId = this.pageRef?.state?.recordId || "";
    console.log("Connected Callback - recordId:", this.recordId);

    // Validate the record ID, check the SAP-required fields, then start the sync process
    if (this.recordId) {
      this.checkAndSync();
    }
  }

  // acc-52: nothing is sent to SAP until every SAP-required field is filled
  checkAndSync() {
    this.showSpinner = true;
    getSyncProblems({ accId: this.recordId })
      .then(async (problems) => {
        const list = problems || [];
        if (list.some((p) => p.startsWith(PARENT_FIELD) && p.includes(PARENT_GO_TO))) {
          try {
            this.parentId = await getParentId({ accId: this.recordId });
          } catch (e) {
            this.parentId = null; // message still shows the parent name, just without a link
          }
        }
        this.syncProblems = list;
        if (this.hasSyncProblems) {
          this.showSpinner = false;
          this.showToast(
            "Account not sent to SAP",
            "Fix the listed fields, then press Account Sync again.",
            "warning"
          );
        } else {
          this.syncAccount();
        }
      })
      .catch((error) => {
        this.showSpinner = false;
        this.errorMessage =
          error?.body?.message || "Could not check the Account before syncing.";
        this.showToast("Error", this.errorMessage, "error");
      });
  }

  syncAccount() {
    console.log("Syncing Account with SAP for recordId:", this.recordId);

    this.showSpinner = true; // Show spinner before calling Apex

    postDataToSAPAccount({ accId: this.recordId })
      .then((result) => {
        console.log("Apex Response:1", result);

        this.resultData = result?.message || result?.responseBody || "";
        this.errorMessage = ""; // Clear previous error messages
        const failed =
          result?.statusCode >= 400 ||
          result?.responseBody === "Error" ||
          /^(Error|Failed)/i.test(this.resultData);
        if (failed) {
          this.showToast(
            "Account sync failed",
            "See the response and the SAP Error field.",
            "error"
          );
        } else if (this.resultData.startsWith("Warning")) {
          // Customer created/updated in SAP, but some child records (e.g. Sales Area) failed
          this.showToast("Synced with errors", this.resultData, "warning");
        } else if (this.resultData.startsWith("Success")) {
          this.showToast("Success", this.resultData, "success");
        } else {
          this.showToast("Info", "Account sync Initiated.", "info");
        }
      })
      .catch((error) => {
        console.error("Error:", error);

        this.resultData = ""; // Clear previous response data

        this.errorMessage =
          error?.body?.message || "Failed to sync Customer with SAP.";
        this.showToast("Error", this.errorMessage, "error");
      })
      .finally(() => {
        console.log("inside finally");
        this.showSpinner = false; // Hide spinner after the process completes

        console.log("this.resultData", this.resultData);

        if (this.resultData.includes("SAP customer created")) {
          // eslint-disable-next-line @lwc/lwc/no-async-operation
          setTimeout(() => {
            this.dispatchEvent(new CloseActionScreenEvent());
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            setTimeout(() => {
              window.location.reload();
            }, 500);
          }, 500);
        }
      });
  }

  showToast(title, message, variant) {
    const event = new ShowToastEvent({
      title: title,
      message: message,
      variant: variant
    });
    this.dispatchEvent(event);
  }
}