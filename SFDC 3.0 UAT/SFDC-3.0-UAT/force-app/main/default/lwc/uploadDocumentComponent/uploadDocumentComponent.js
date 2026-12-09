import { LightningElement, api, wire } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import uploadFile from "@salesforce/apex/FileUploadController.uploadFile";
import uploadFileWithType from "@salesforce/apex/FileUploadController.uploadFileWithType";
import getDocumentTypes from "@salesforce/apex/FileUploadController.getDocumentTypes";
import getAccountFiles from "@salesforce/apex/FileUploadController.getAccountFiles";
import { CurrentPageReference, NavigationMixin } from "lightning/navigation";
import { notifyRecordUpdateAvailable } from "lightning/uiRecordApi";

export default class FileUploadComponent extends NavigationMixin(LightningElement) {
  @api recordId;
  // acc-20: when true (set on the Account record pages), the user must pick a document type
  // (ContentVersion.ContentVersion__c) and files are limited to what the SAP account sync sends.
  @api showDocumentType = false;
  selectedFiles = [];
  selectedDocumentType;
  documentTypeOptions = [];
  uploading = false; // acc-46: typed card spinner / disabled state
  accountFiles = []; // acc-20: files on the Account with their Type (typed card only)
  filesLoaded = false;
  MAX_FILE_SIZE = 5 * 1024 * 1024; // 5 MB
  TYPED_MAX_FILE_SIZE = 2 * 1024 * 1024; // acc-20: 2 MB, whole Account sync payload must fit the Apex heap

  get cardTitle() {
    return this.showDocumentType
      ? "Upload Customer Document"
      : "Upload Tax Exemption Document";
  }

  get acceptedFormats() {
    // acc-20: SFtoSAPTransformer only sends PDF, DOCX, XLSX and PPTX files to SAP
    return this.showDocumentType ? ".pdf,.docx,.xlsx" : ".pdf,.docx";
  }

  get maxFileSize() {
    return this.showDocumentType
      ? this.TYPED_MAX_FILE_SIZE
      : this.MAX_FILE_SIZE;
  }

  get maxFileSizeLabel() {
    return this.showDocumentType ? "2 MB" : "5 MB";
  }

  @wire(getDocumentTypes)
  wiredDocumentTypes({ data, error }) {
    if (data) {
      this.documentTypeOptions = data;
    } else if (error && this.showDocumentType) {
      this.showToast("Error", "Document types could not be loaded.", "error");
    }
  }

  // acc-20: the typed card lists the Account's files with their Type (the standard Files list cannot show it)
  connectedCallback() {
    if (this.showDocumentType) {
      this.loadAccountFiles();
    }
  }

  loadAccountFiles() {
    const recordId = this.targetRecordId;
    if (!recordId) {
      return Promise.resolve();
    }
    return getAccountFiles({ recordId })
      .then((data) => {
        this.accountFiles = data || [];
      })
      .catch(() => {
        this.accountFiles = [];
      })
      .finally(() => {
        this.filesLoaded = true;
      });
  }

  get hasAccountFiles() {
    return this.accountFiles.length > 0;
  }

  get filesHeading() {
    const count = this.accountFiles.length;
    return `Files (${count >= 200 ? "200+" : count})`;
  }

  get accountFileItems() {
    const icons = {
      pdf: "doctype:pdf",
      doc: "doctype:word",
      docx: "doctype:word",
      xls: "doctype:excel",
      xlsx: "doctype:excel",
      csv: "doctype:csv",
      ppt: "doctype:ppt",
      pptx: "doctype:ppt",
      txt: "doctype:txt",
      png: "doctype:image",
      jpg: "doctype:image",
      jpeg: "doctype:image",
      gif: "doctype:image",
      zip: "doctype:zip"
    };
    // card shows the 3 newest; View All opens the full list
    return this.accountFiles.slice(0, 3).map((file) => {
      const extension = (file.fileExtension || "").toLowerCase();
      return {
        id: file.contentDocumentId,
        title: file.title,
        docTypeLabel: file.docType || "No type",
        modifiedDate: file.modifiedDate,
        size: this.formatFileSize(file.sizeBytes),
        extension,
        icon: icons[extension] || "doctype:attachment"
      };
    });
  }

  formatFileSize(bytes) {
    if (bytes == null) {
      return "";
    }
    if (bytes < 1024) {
      return `${bytes}B`;
    }
    return bytes < 1024 * 1024
      ? `${Math.round(bytes / 1024)}KB`
      : `${(bytes / (1024 * 1024)).toFixed(1)}MB`;
  }

  handleOpenFile(event) {
    event.preventDefault();
    const fileId = event.currentTarget.dataset.id;
    this[NavigationMixin.Navigate]({
      type: "standard__namedPage",
      attributes: { pageName: "filePreview" },
      state: {
        recordIds: this.accountFiles.map((file) => file.contentDocumentId).join(","),
        selectedRecordId: fileId
      }
    });
  }

  // View All opens the standard Files related list of the Account
  handleViewAllFiles(event) {
    event.preventDefault();
    this[NavigationMixin.Navigate]({
      type: "standard__recordRelationshipPage",
      attributes: {
        recordId: this.targetRecordId,
        objectApiName: "Account",
        relationshipApiName: "AttachedContentDocuments",
        actionName: "view"
      }
    });
  }

  get isCustomerAql() {
    return this.showDocumentType && this.selectedDocumentType === "Customer AQL";
  }

  get hasSelectedFiles() {
    return this.selectedFiles.length > 0;
  }

  // acc-46: pills for the typed card (doctype icon + size)
  get selectedFileItems() {
    const icons = { pdf: "doctype:pdf", docx: "doctype:word", xlsx: "doctype:excel" };
    return this.selectedFiles.map((file, index) => {
      const extension = file.name.includes(".")
        ? file.name.split(".").pop().toLowerCase()
        : "";
      return {
        key: `${index}-${file.name}`,
        name: file.name,
        label: `${file.name} (${this.formatSize(file.size)})`,
        icon: icons[extension] || "doctype:attachment"
      };
    });
  }

  get uploadDisabled() {
    return this.uploading || !this.selectedDocumentType || !this.hasSelectedFiles;
  }

  formatSize(bytes) {
    return bytes >= 1024 * 1024
      ? `${(bytes / (1024 * 1024)).toFixed(1)} MB`
      : `${Math.max(1, Math.round(bytes / 1024))} KB`;
  }

  handleRemoveFile(event) {
    const key = event.target.name;
    this.selectedFiles = this.selectedFiles.filter(
      (file, index) => `${index}-${file.name}` !== key
    );
  }

  handleDocumentTypeChange(event) {
    this.selectedDocumentType = event.detail.value;
  }

  handleFileChange(event) {
    // lightning-input (typed card) puts files on event.detail; the plain <input> uses event.target
    const files = event.detail?.files || event.target.files || [];
    this.selectedFiles = Array.from(files).filter((file) => {
      const extension = file.name.includes(".")
        ? file.name.split(".").pop().toLowerCase()
        : "";
      if (
        this.showDocumentType &&
        !["pdf", "docx", "xlsx"].includes(extension)
      ) {
        this.showToast(
          "Error",
          `${file.name} is not a PDF, DOCX or XLSX file and was not selected.`,
          "error"
        );
        return false;
      }
      if (file.size > this.maxFileSize) {
        this.showToast(
          "Error",
          `${file.name} is larger than ${this.maxFileSizeLabel} and was not selected.`,
          "error"
        );
        return false;
      }
      return true;
    });
  }

  urlRecordId;

  @wire(CurrentPageReference)
  getCurrentPageReference(currentPageReference) {
    if (currentPageReference) {
      this.urlRecordId = currentPageReference.state.recordId; // Extract the 'recordId' parameter from the URL.
      console.log("URL Record ID1:" + this.urlRecordId);
    }
  }

  // Record the file is linked to. Without the document type (Order, Credit Mgmt, Experience site) it is the
  // URL's recordId, as before. acc-20: on Account record pages (no recordId in the URL) keep the page's recordId.
  get targetRecordId() {
    return this.showDocumentType
      ? this.urlRecordId || this.recordId
      : this.urlRecordId;
  }

  handleUploadFiles() {
    if (this.showDocumentType && !this.selectedDocumentType) {
      this.showToast("Warning", "Please select a document type.", "warning");
      return;
    }
    if (this.selectedFiles.length === 0) {
      this.showToast(
        "Warning",
        `No valid files selected for upload. File size should be less than ${this.maxFileSizeLabel}`,
        "warning"
      );
      return;
    }

    if (this.showDocumentType) {
      this.uploadTypedFiles();
      return;
    }

    this.selectedFiles.forEach((file) => {
      const reader = new FileReader();
      reader.onload = () => {
        const base64 = reader.result.split(",")[1];
        this.uploadToServer(file.name, base64);
        console.log("URL Record ID2:" + this.targetRecordId);
      };
      reader.readAsDataURL(file);
      console.log("URL Record ID3:" + this.targetRecordId);
    });
  }

  // acc-46: typed card shows a spinner during the upload and clears the form when every file succeeded
  async uploadTypedFiles() {
    this.uploading = true;
    try {
      const results = await Promise.all(
        this.selectedFiles.map((file) =>
          this.readAsBase64(file).then((base64) =>
            this.uploadToServer(file.name, base64)
          )
        )
      );
      if (results.every((ok) => ok)) {
        this.selectedFiles = [];
        this.selectedDocumentType = undefined;
      }
      await this.loadAccountFiles();
    } finally {
      this.uploading = false;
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

  uploadToServer(fileName, base64Data) {
    const request = this.showDocumentType
      ? uploadFileWithType({
          recordId: this.targetRecordId,
          fileName: fileName,
          fileContent: base64Data,
          documentType: this.selectedDocumentType
        })
      : uploadFile({
          recordId: this.targetRecordId,
          fileName: fileName,
          fileContent: base64Data
        });
    // returns true/false so the typed card knows whether to clear the form
    return request
      .then(() => {
        if (this.showDocumentType) {
          // acc-46: Customer AQL uploads also set Account.Customer_AQL__c server-side; refresh the page fields
          notifyRecordUpdateAvailable([{ recordId: this.targetRecordId }]);
          this.showToast(
            "Success",
            this.isCustomerAql
              ? `${fileName} uploaded and Customer AQL set to Customer.`
              : `${fileName} uploaded successfully.`,
            "success"
          );
          return true;
        }
        this.showToast(
          "Success",
          `${fileName} uploaded successfully.`,
          "success"
        );
        return true;
      })
      .catch((error) => {
        console.log(error.body);
        this.showToast(
          "Error",
          `Failed to upload ${fileName}: ${error?.body?.message || error?.message || "Unknown error"}`,
          "error"
        );
        return false;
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