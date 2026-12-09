import { LightningElement, api } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import {
  FlowAttributeChangeEvent,
  FlowNavigationNextEvent
} from "lightning/flowSupport";
import getPreview from "@salesforce/apex/SendToFinancePreviewController.getPreview";
import uploadFileWithType from "@salesforce/apex/FileUploadController.uploadFileWithType";

// Same limits as uploadDocumentComponent in typed mode (SAP account sync only sends these types)
const ALLOWED_EXTENSIONS = ["pdf", "docx", "xlsx"];
const MAX_FILE_SIZE = 2 * 1024 * 1024; // 2 MB
const SECTION_ORDER = ["Sales Recommendation", "Account", "Comments"];
const DOCUMENTS_KEY = "documents";

export default class SendToFinancePreview extends NavigationMixin(
  LightningElement
) {
  @api recordId;
  @api userChoice;

  isLoading = true;
  isBusy = false; // set after the first footer click to prevent double sends
  isSending = false;
  errorMessage;
  preview;
  uploadingType; // document type currently uploading
  pendingType; // document type the file picker was opened for
  closedSections = {};
  _loaded = false;

  connectedCallback() {
    if (this._loaded) {
      return;
    }
    this._loaded = true;
    this.load();
  }

  async load(silent) {
    if (!silent) {
      this.isLoading = true;
    }
    try {
      this.preview = await getPreview({ accountId: this.recordId });
      this.errorMessage = undefined;
    } catch (error) {
      this.errorMessage = this.reduceError(error);
    } finally {
      this.isLoading = false;
    }
  }

  reduceError(error) {
    return (
      (error && error.body && error.body.message) ||
      (error && error.message) ||
      "The preview could not be loaded."
    );
  }

  // ---------- state ----------
  get hasError() {
    return !this.isLoading && !!this.errorMessage;
  }

  get isBlocked() {
    return (
      !this.isLoading &&
      !this.errorMessage &&
      !!this.preview &&
      !this.preview.canSend
    );
  }

  get isReady() {
    return (
      !this.isLoading &&
      !this.errorMessage &&
      !!this.preview &&
      !!this.preview.canSend
    );
  }

  get showCloseOnly() {
    return this.hasError || this.isBlocked;
  }

  get blockedMessage() {
    return (
      (this.preview && this.preview.blockedMessage) ||
      "Sending to Finance is not available for this account."
    );
  }

  get missingCount() {
    return (this.preview && this.preview.missingCount) || 0;
  }

  get hasMissing() {
    return this.missingCount > 0;
  }

  get sendLabel() {
    return this.hasMissing ? "Send Anyway" : "Send";
  }

  // ---------- email header ----------
  get toRecipients() {
    return (this.preview && this.preview.toRecipients) || "—";
  }

  get ccRecipients() {
    return this.preview && this.preview.ccRecipients;
  }

  get subject() {
    return (this.preview && this.preview.subject) || "—";
  }

  get accountName() {
    return this.preview && this.preview.accountName;
  }

  // ---------- banner ----------
  get bannerTitle() {
    const n = this.missingCount;
    return n + (n === 1 ? " item needs attention" : " items need attention");
  }

  get missingItems() {
    const items = [];
    this.orderedSections.forEach((s) =>
      s.rows.forEach((r) => {
        if (r.missing) {
          items.push({ key: r.key, label: r.label });
        }
      })
    );
    this.documents.forEach((d) => {
      if (d.missing) {
        items.push({ key: d.key, label: d.docType + " (document)" });
      }
    });
    return items;
  }

  // ---------- sections ----------
  get orderedSections() {
    const list = ((this.preview && this.preview.sections) || []).map(
      (s, i) => ({
        key: "sec-" + i,
        title: s.title,
        isComments: s.title === "Comments",
        rows: (s.rows || []).map((r, j) => this.decorateRow(r, "f-" + i + "-" + j))
      })
    );
    const rank = (t) => {
      const idx = SECTION_ORDER.indexOf(t);
      return idx === -1 ? SECTION_ORDER.length : idx;
    };
    return list.sort((a, b) => rank(a.title) - rank(b.title));
  }

  decorateRow(r, key) {
    const label = r.label || "";
    let shortLabel = label;
    let helptext;
    if (/^(Sales Area|Company Code)\s.*Payment Terms$/i.test(label)) {
      const core = label
        .replace(/^(Sales Area|Company Code)\s+/i, "")
        .replace(/\s*-\s*Payment Terms$/i, "");
      const first = core.split(" / ")[0].replace(" - ", " ");
      shortLabel = "Payment Terms – " + first;
      helptext = label;
    }
    return {
      key,
      label: shortLabel,
      helptext,
      value: r.value,
      missing: !!r.missing,
      hintText: r.hintText,
      showHint: !r.missing && !!r.hintText
    };
  }

  get sectionViews() {
    return this.orderedSections.map((s) => {
      const size = s.isComments ? 1 : 2;
      const rowsOut = [];
      for (let i = 0; i < s.rows.length; i += size) {
        rowsOut.push({
          key: s.key + "-row-" + i,
          items: s.rows.slice(i, i + size)
        });
      }
      return { ...this.sectionState(s.key), key: s.key, title: s.title, rowsOut };
    });
  }

  sectionState(key) {
    const open = !this.closedSections[key];
    return {
      isOpen: open,
      sectionClass: open ? "slds-section slds-is-open" : "slds-section",
      expanded: open ? "true" : "false",
      toggleLabel: (open ? "Collapse " : "Expand ") + "section"
    };
  }

  get documentsSection() {
    return { ...this.sectionState(DOCUMENTS_KEY), key: DOCUMENTS_KEY };
  }

  get documents() {
    return ((this.preview && this.preview.documents) || []).map((d, i) => {
      const files = (d.files || []).map((f) => ({
        key: "d-" + i + "-" + f.contentDocumentId,
        contentDocumentId: f.contentDocumentId,
        href: "/lightning/r/ContentDocument/" + f.contentDocumentId + "/view",
        name: f.title + (f.fileExtension ? "." + f.fileExtension : ""),
        size: this.formatSize(f.sizeMb),
        tooLarge: f.willAttach === false
      }));
      return {
        key: "doc-" + i,
        docType: d.docType,
        missing: !!d.missing,
        files,
        hasFiles: files.length > 0,
        uploading: this.uploadingType === d.docType,
        uploadDisabled: !!this.uploadingType || this.isBusy,
        uploadAlt: "Upload " + d.docType
      };
    });
  }

  formatSize(sizeMb) {
    if (sizeMb === null || sizeMb === undefined) {
      return "";
    }
    if (sizeMb >= 1) {
      return sizeMb.toFixed(1) + " MB";
    }
    const kb = Math.round(sizeMb * 1024);
    return kb < 1 ? "< 1 KB" : kb + " KB";
  }

  // ---------- interactions ----------
  handleToggle(event) {
    const key = event.currentTarget.dataset.key;
    this.closedSections = { ...this.closedSections, [key]: !this.closedSections[key] };
  }

  handleGoTo(event) {
    const key = event.currentTarget.dataset.key;
    // open the section holding the item first
    let sectionKey = DOCUMENTS_KEY;
    if (key.startsWith("f-")) {
      sectionKey = "sec-" + key.split("-")[1];
    }
    if (this.closedSections[sectionKey]) {
      this.closedSections = { ...this.closedSections, [sectionKey]: false };
    }
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    setTimeout(() => {
      const el = this.template.querySelector('[data-item="' + key + '"]');
      if (el) {
        el.scrollIntoView({ behavior: "smooth", block: "center" });
      }
    }, 0);
  }

  handleOpenFile(event) {
    event.preventDefault();
    const id = event.currentTarget.dataset.id;
    this[NavigationMixin.Navigate]({
      type: "standard__namedPage",
      attributes: { pageName: "filePreview" },
      state: { selectedRecordId: id }
    });
  }

  handleUploadClick(event) {
    this.pendingType = event.currentTarget.dataset.type;
    const input = this.template.querySelector("input.file-input");
    if (input) {
      input.value = "";
      input.click();
    }
  }

  async handleFileSelected(event) {
    const file = event.target.files && event.target.files[0];
    const docType = this.pendingType;
    if (!file || !docType) {
      return;
    }
    const extension = file.name.includes(".")
      ? file.name.split(".").pop().toLowerCase()
      : "";
    if (!ALLOWED_EXTENSIONS.includes(extension)) {
      this.showToast("Error", file.name + " is not a PDF, DOCX or XLSX file.", "error");
      return;
    }
    if (file.size > MAX_FILE_SIZE) {
      this.showToast("Error", file.name + " is larger than 2 MB.", "error");
      return;
    }
    this.uploadingType = docType;
    try {
      const base64 = await this.readAsBase64(file);
      await uploadFileWithType({
        recordId: this.recordId,
        fileName: file.name,
        fileContent: base64,
        documentType: docType
      });
      this.showToast("Success", docType + " uploaded.", "success");
      await this.load(true);
    } catch (error) {
      this.showToast("Error", this.reduceError(error), "error");
    } finally {
      this.uploadingType = undefined;
      this.pendingType = undefined;
    }
  }

  readAsBase64(file) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(reader.result.split(",")[1]);
      reader.onerror = () => reject(reader.error);
      reader.readAsDataURL(file);
    });
  }

  showToast(title, message, variant) {
    this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
  }

  handleSend() {
    this.finish("send", true);
  }

  handleCancel() {
    this.finish("close", false);
  }

  finish(choice, sending) {
    if (this.isBusy) {
      return;
    }
    this.isBusy = true;
    this.isSending = sending;
    this.userChoice = choice;
    this.dispatchEvent(new FlowAttributeChangeEvent("userChoice", choice));
    this.dispatchEvent(new FlowNavigationNextEvent());
  }
}