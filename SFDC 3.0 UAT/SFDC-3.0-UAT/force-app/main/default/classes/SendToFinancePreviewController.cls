/**
 * Account UFRS-29: data for the Send To Finance preview (LWC). Shows exactly what SalesRecommendationNotifier.sendManual
 * will email (same getters as the Sales_Recommendation_Finance template) plus a checklist of the Finance document types.
 * Every blank value ("-") and every document type without a file counts as missing.
 *
 * Read-only; nothing is sent. The gate is the same check, with the same messages, as sendManual and runs before any
 * account data is read. After the gate (which needs edit access to the account) the template getters read in system
 * mode, as the email does. Never throws to the LWC: an unexpected error is logged to Error_Log__c.
 */
public with sharing class SendToFinancePreviewController {

    private static final String CLASS_NAME = 'SendToFinancePreviewController';
    private static final String GENERIC_ERROR = 'The preview could not be loaded. Please try again or contact your administrator.';
    /** Fixed checklist order (same set as SalesRecommendationNotifier.ATTACH_TYPES). */
    private static final List<String> DOC_TYPES = new List<String>{
        'W-9', 'ST-3', 'Credit Application', 'Resale Certificate', 'Sales & Use Tax', 'Legal Document'
    };

    public class Preview {
        @AuraEnabled public Boolean canSend = false;
        @AuraEnabled public String blockedMessage;
        @AuraEnabled public Integer missingCount = 0;
        @AuraEnabled public String accountName;
        @AuraEnabled public List<Section> sections = new List<Section>();
        @AuraEnabled public List<DocType> documents = new List<DocType>();
        @AuraEnabled public String toRecipients;
        @AuraEnabled public String ccRecipients;
        @AuraEnabled public String subject;
    }

    public class Section {
        @AuraEnabled public String title;
        @AuraEnabled public List<Item> rows = new List<Item>();
    }

    public class Item {
        @AuraEnabled public String label;
        @AuraEnabled public String value;
        @AuraEnabled public Boolean missing;
        @AuraEnabled public String hintText;
    }

    public class DocType {
        @AuraEnabled public String docType;
        @AuraEnabled public Boolean missing;
        @AuraEnabled public List<DocFile> files = new List<DocFile>();
    }

    public class DocFile {
        @AuraEnabled public Id contentDocumentId;
        @AuraEnabled public String title;
        @AuraEnabled public String fileExtension;
        @AuraEnabled public Decimal sizeMb;
        @AuraEnabled public Boolean willAttach;
    }

    @AuraEnabled
    public static Preview getPreview(Id accountId) {
        Preview p = new Preview();
        Boolean previousRender = SalesRecommendationNoticeController.renderAllowed;
        try {
            SalesRecommendationNotifier.PreviewGate gate = SalesRecommendationNotifier.previewGate(accountId);
            if (gate.message != null) {
                p.blockedMessage = gate.message;
                return p;
            }
            p.toRecipients = gate.toRecipients;
            p.ccRecipients = gate.ccRecipients;
            SalesRecommendationNoticeController ctrl = new SalesRecommendationNoticeController();
            ctrl.accountId = accountId;
            List<SalesRecommendationNoticeController.Row> rec;
            List<SalesRecommendationNoticeController.Row> comments;
            List<SalesRecommendationNoticeController.Row> acct;
            SalesRecommendationNoticeController.renderAllowed = true;
            try {
                p.accountName = ctrl.getAccountName();
                rec = ctrl.getRecommendationRows();
                comments = ctrl.getCommentRows();
                acct = ctrl.getAccountRows();
                p.subject = subject(accountId, p.accountName);
            } finally {
                SalesRecommendationNoticeController.renderAllowed = previousRender;
            }
            p.sections.add(section('Sales Recommendation', rec, 'Sales Recommendation'));
            p.sections.add(section('Comments', comments, 'Comments'));
            p.sections.add(section('Account', acct, 'Account'));
            for (Section s : p.sections) {
                for (Item i : s.rows) {
                    if (i.missing) {
                        p.missingCount++;
                    }
                }
            }
            p.documents = documents(accountId);
            for (DocType d : p.documents) {
                if (d.missing) {
                    p.missingCount++;
                }
            }
            p.canSend = true;
            return p;
        } catch (Exception e) {
            SalesRecommendationNoticeController.renderAllowed = previousRender;
            try {
                ExceptionLogger.logErrorList(new List<Error_Log__c>{
                    ExceptionLogger.logError(CLASS_NAME, 'getPreview', 'PreviewError',
                        accountId == null ? null : String.valueOf(accountId), String.valueOf(e.getMessage()).left(255), true)
                });
            } catch (Exception ignore) {
                // logging must never fail the caller
            }
            Preview failed = new Preview();
            failed.blockedMessage = GENERIC_ERROR;
            return failed;
        }
    }

    /** A "-" or blank value is missing; a "-" label (the getters' no-data row) is shown under the fallback label with no value. */
    private static Section section(String title, List<SalesRecommendationNoticeController.Row> rows, String fallbackLabel) {
        Section s = new Section();
        s.title = title;
        for (SalesRecommendationNoticeController.Row r : rows) {
            Item i = new Item();
            Boolean noLabel = String.isBlank(r.label) || '-'.equals(r.label.trim());
            i.label = noLabel ? fallbackLabel : r.label;
            Boolean noValue = String.isBlank(r.value) || '-'.equals(r.value.trim());
            i.value = noValue ? '' : r.value;
            i.missing = noValue;
            if (noValue && 'SAP Customer Number'.equals(r.label)) {
                // assigned by SAP after the account is created: shown with a hint, not counted as missing
                i.missing = false;
                i.hintText = 'Assigned by SAP after creation';
            }
            s.rows.add(i);
        }
        return s;
    }

    /** Subject as the send renders it (stored template render); falls back to the raw template subject. Never throws. */
    private static String subject(Id accountId, String accountName) {
        String raw = null;
        try {
            List<EmailTemplate> tpl = [
                SELECT Id, Subject FROM EmailTemplate
                WHERE DeveloperName = :SalesRecommendationNotifier.TEMPLATE
                WITH SYSTEM_MODE LIMIT 1
            ];
            if (tpl.isEmpty()) {
                return null;
            }
            raw = tpl[0].Subject;
            String rendered = Messaging.renderStoredEmailTemplate(tpl[0].Id, UserInfo.getUserId(), accountId).getSubject();
            return String.isBlank(rendered) ? raw : rendered;
        } catch (Exception e) {
            return raw;
        }
    }

    private static List<DocType> documents(Id accountId) {
        Map<String, DocType> byType = new Map<String, DocType>();
        List<DocType> out = new List<DocType>();
        for (String t : DOC_TYPES) {
            DocType d = new DocType();
            d.docType = t;
            d.missing = true;
            byType.put(t, d);
            out.add(d);
        }
        // same query and caps as the send (latest version, Finance types, 10 MB / 20 files)
        for (SalesRecommendationNotifier.TypedFile f : SalesRecommendationNotifier.selectAttachments(accountId).allFiles) {
            DocType d = byType.get(f.docType);
            if (d == null) {
                continue;
            }
            DocFile df = new DocFile();
            df.contentDocumentId = f.contentDocumentId;
            df.title = f.title;
            df.fileExtension = f.fileExtension;
            df.sizeMb = (Decimal.valueOf(f.sizeBytes) / 1048576).setScale(2);
            df.willAttach = f.willAttach;
            d.files.add(df);
            d.missing = false;
        }
        return out;
    }
}