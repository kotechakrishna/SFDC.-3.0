// dmsDrawingRetrieval.js: Fetches and displays SAP DMS drawing/document files from CPI.
// Used on the Product2 record detail page. Auto-loads on page open, displays files with
// type-based icons, and enables browser download of base64-encoded file content on click.
import { LightningElement, api } from 'lwc';
import getDrawings from '@salesforce/apex/DmsDrawingRetrievalController.getDrawings';

// File type code to SLDS doctype icon mapping for SAP DMS FILE_TYPE values
const FILE_TYPE_ICON_MAP = {
    'WRD': 'doctype:word',
    'XLS': 'doctype:excel',
    'PDF': 'doctype:pdf',
    'PPT': 'doctype:ppt',
    'IMG': 'doctype:image',
    'TXT': 'doctype:txt',
    'CSV': 'doctype:csv',
    'ZIP': 'doctype:zip'
};

// File extension to SLDS doctype icon mapping for filename-based resolution
const EXTENSION_ICON_MAP = {
    'doc': 'doctype:word',
    'docx': 'doctype:word',
    'xls': 'doctype:excel',
    'xlsx': 'doctype:excel',
    'pdf': 'doctype:pdf',
    'ppt': 'doctype:ppt',
    'pptx': 'doctype:ppt',
    'jpg': 'doctype:image',
    'jpeg': 'doctype:image',
    'png': 'doctype:image',
    'bmp': 'doctype:image',
    'gif': 'doctype:image',
    'txt': 'doctype:txt',
    'csv': 'doctype:csv',
    'zip': 'doctype:zip',
    'rar': 'doctype:zip'
};

// File extension to MIME type mapping for blob download
const MIME_TYPE_MAP = {
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'pdf': 'application/pdf',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'bmp': 'image/bmp',
    'gif': 'image/gif',
    'txt': 'text/plain',
    'csv': 'text/csv',
    'zip': 'application/zip',
    'rar': 'application/x-rar-compressed'
};

const DEFAULT_ICON = 'doctype:attachment';
const DEFAULT_MIME = 'application/octet-stream';
const CARD_TITLE = 'DMS Documents';
const CARD_ICON = 'doctype:attachment';

export default class DmsDrawingRetrieval extends LightningElement {
    // Public property set by record page context
    @api recordId;

    // Component state
    isLoading = false;
    files = [];
    errorMessage = '';

    // Getters for template conditional rendering
    get hasFiles() {
        return this.files.length > 0;
    }

    get hasError() {
        return !!this.errorMessage;
    }

    get showNoResults() {
        return !this.hasFiles && !this.isLoading && !this.hasError;
    }

    get cardTitle() {
        return CARD_TITLE;
    }

    get cardIcon() {
        return CARD_ICON;
    }

    // Auto-fetch drawings when component is inserted into the DOM
    connectedCallback() {
        this._fetchDrawings();
    }

    // Refresh button click handler - re-fetches drawings from CPI
    handleRefresh() {
        this._fetchDrawings();
    }

    // Dismiss inline error message banner
    handleCloseError() {
        this.errorMessage = '';
    }

    // Preview state
    isPreviewOpen = false;
    previewFileIndex = null;
    previewDataUrl = '';
    previewTextContent = '';

    // Previewable MIME categories
    static PREVIEW_IMAGE_EXTENSIONS = new Set(['jpg', 'jpeg', 'png', 'gif', 'bmp']);
    static PREVIEW_TEXT_EXTENSIONS = new Set(['txt', 'csv']);

    get previewFile() {
        return this.previewFileIndex !== null ? this.files[this.previewFileIndex] : null;
    }

    get previewFilename() {
        return this.previewFile ? this.previewFile.filename : '';
    }

    get previewIcon() {
        return this.previewFile ? this.previewFile.icon : DEFAULT_ICON;
    }

    get previewMeta() {
        const f = this.previewFile;
        if (!f) return '';
        return `${f.documentType} | v${f.documentVersion}`;
    }

    get _previewExtension() {
        return this.previewFile ? this._getFileExtension(this.previewFile.filename) : '';
    }

    get isPreviewPdf() {
        return this._previewExtension === 'pdf';
    }

    get isPreviewImage() {
        return DmsDrawingRetrieval.PREVIEW_IMAGE_EXTENSIONS.has(this._previewExtension);
    }

    get isPreviewText() {
        return DmsDrawingRetrieval.PREVIEW_TEXT_EXTENSIONS.has(this._previewExtension);
    }

    get isPreviewUnsupported() {
        return !this.isPreviewPdf && !this.isPreviewImage && !this.isPreviewText;
    }

    // File tile click handler - opens preview modal instead of downloading directly
    handleFileDownload(event) {
        const fileIndex = event.currentTarget.dataset.index;
        const file = this.files[fileIndex];
        if (!file || !file.data) {
            return;
        }

        this.previewFileIndex = parseInt(fileIndex, 10);
        const ext = this._getFileExtension(file.filename);

        if (ext === 'pdf') {
            // PDFs cannot be previewed inline due to LWS restrictions on data URIs and
            // Blob MIME types in iframes. Open in a new tab for preview instead.
            const mime = MIME_TYPE_MAP[ext] || DEFAULT_MIME;
            const byteCharacters = atob(file.data);
            const byteNumbers = new Array(byteCharacters.length);
            for (let i = 0; i < byteCharacters.length; i++) {
                byteNumbers[i] = byteCharacters.charCodeAt(i);
            }
            const blob = new Blob([new Uint8Array(byteNumbers)], { type: mime });
            const url = URL.createObjectURL(blob);
            window.open(url, '_blank');
            // Revoke after a delay so the tab has time to load
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            setTimeout(() => URL.revokeObjectURL(url), 10000);
            return;
        }

        if (DmsDrawingRetrieval.PREVIEW_IMAGE_EXTENSIONS.has(ext)) {
            this.previewDataUrl = `data:${MIME_TYPE_MAP[ext] || DEFAULT_MIME};base64,${file.data}`;
            this.previewTextContent = '';
        } else if (DmsDrawingRetrieval.PREVIEW_TEXT_EXTENSIONS.has(ext)) {
            try {
                this.previewTextContent = atob(file.data);
            } catch (e) {
                this.previewTextContent = '(Unable to decode file content)';
            }
            this.previewDataUrl = '';
        } else {
            this.previewDataUrl = '';
            this.previewTextContent = '';
        }

        this.isPreviewOpen = true;
    }

    handleClosePreview() {
        this.isPreviewOpen = false;
        this.previewFileIndex = null;
        this.previewDataUrl = '';
        this.previewTextContent = '';
    }

    // Download from preview modal
    handleDownloadFromPreview() {
        const file = this.previewFile;
        if (!file || !file.data) {
            return;
        }
        this._downloadFile(file);
    }

    // Shared download logic
    _downloadFile(file) {
        const byteCharacters = atob(file.data);
        const byteNumbers = new Array(byteCharacters.length);
        for (let i = 0; i < byteCharacters.length; i++) {
            byteNumbers[i] = byteCharacters.charCodeAt(i);
        }
        const byteArray = new Uint8Array(byteNumbers);

        // LWS only allows Blob MIME types from a fixed allow-list;
        // use application/octet-stream so the download attribute controls the filename/extension
        const blob = new Blob([byteArray], { type: 'application/octet-stream' });
        const url = URL.createObjectURL(blob);
        const link = document.createElement('a');
        link.href = url;
        link.download = file.filename;
        document.body.appendChild(link);
        link.click();
        document.body.removeChild(link);
        URL.revokeObjectURL(url);
    }

    // Fetches DMS documents from CPI via Apex controller
    _fetchDrawings() {
        this.isLoading = true;
        this.errorMessage = '';
        getDrawings({ productId: this.recordId })
            .then(result => {
                this._handleResponse(result);
            })
            .catch(error => {
                this.errorMessage = error.body?.message ?? 'Failed to fetch DMS documents.';
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    // Processes CPI callout response - parses file list on success, shows error on failure
    _handleResponse(result) {
        if (result.statusCode === 200) {
            this._parseFiles(result.responseBody);
        } else {
            this.files = [];
            this.errorMessage = result.message ?? 'Failed to fetch DMS documents.';
        }
    }

    // Parses the E_DMS_FILES_DETAIL.item array from CPI JSON response into display-ready file objects
    _parseFiles(responseBody) {
        try {
            const data = JSON.parse(responseBody);
            const detail = data.E_DMS_FILES_DETAIL || {};
            // CPI returns files under E_DMS_FILES_DETAIL.item; handle single item (object) or multiple (array)
            let dmsFiles = detail.item || [];
            if (!Array.isArray(dmsFiles)) {
                dmsFiles = [dmsFiles];
            }

            // Filter out entries with blank/empty DATA or FILENAME, then map to display objects
            this.files = dmsFiles
                .filter(file => file.FILENAME && file.DATA)
                .map((file, index) => {
                    const filename = file.FILENAME || '';
                    const fileType = file.FILE_TYPE || '';
                    const icon = this._resolveIcon(fileType, filename);

                    return {
                        id: index,
                        filename: filename,
                        fileType: fileType,
                        documentNumber: file.DOKNR || '',
                        documentType: file.DOKAR || '',
                        documentVersion: file.DOKVR || '',
                        documentPart: file.DOKTL || '',
                        icon: icon,
                        data: file.DATA
                    };
                });
        } catch (e) {
            this.files = [];
            this.errorMessage = 'Failed to parse DMS documents response.';
        }
    }

    // Resolves the SLDS icon name from FILE_TYPE code first, then filename extension fallback
    _resolveIcon(fileType, filename) {
        // Try FILE_TYPE code mapping first (e.g., WRD, XLS, PDF)
        if (fileType && FILE_TYPE_ICON_MAP[fileType]) {
            return FILE_TYPE_ICON_MAP[fileType];
        }

        // Fall back to filename extension mapping
        const extension = this._getFileExtension(filename);
        if (extension && EXTENSION_ICON_MAP[extension]) {
            return EXTENSION_ICON_MAP[extension];
        }

        return DEFAULT_ICON;
    }

    // Extracts lowercase file extension from a filename string
    _getFileExtension(filename) {
        if (!filename || filename.lastIndexOf('.') === -1) {
            return '';
        }
        return filename.substring(filename.lastIndexOf('.') + 1).toLowerCase();
    }
}