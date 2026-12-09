/**
 * Data for the "Quote Approval Request" Visualforce email template (19-Oct-2026): quote and
 * customer details, a line table, totals, the approval request (submitter, comment) and the
 * Approve / Reject mailto links to the QuoteApprovalReply email service. The attached PDF uses
 * the same quotation as Create Price Quotation (PgpQuotationHtml).
 */
public without sharing class QuoteApprovalEmailController {

    public Id quoteId { get; set; }

    /** Decision mode (set by the Quote Decision email templates): 'Approved' or 'Rejected'. Blank = the
        normal approval request email (with Approve / Reject buttons). */
    public String decisionMode { get; set; }

    /** True when rendered in a preview (the Approve/Reject buttons are shown disabled, not clickable). */
    public Boolean isPreview { get; set; }

    public Boolean getIsApproved() { return decisionMode == 'Approved'; }
    public Boolean getIsRejected() { return decisionMode == 'Rejected'; }
    public Boolean getIsDecision() { return getIsApproved() || getIsRejected(); }

    /**
     * Payment term for display (UFRS-47): the picklist label with the leading SAP code stripped,
     * e.g. "Z002 - 15 Days from BL Date" -> "15 Days from BL Date". The query uses toLabel so the
     * field already holds the label; this removes the "Zxxx - " prefix so users never see the code.
     */
    public String getPaymentTermLabel() {
        String label = quote().Payment_Terms__c;
        if (String.isBlank(label)) {
            return null;
        }
        Matcher m = Pattern.compile('^\\s*[A-Za-z0-9]{2,8}\\s*-\\s*(.+)$').matcher(label);
        return m.matches() ? m.group(1).trim() : label.trim();
    }

    /** For the rejected notice: the rejecting approver's comment, else the quote reason, else a default. */
    public String getDecisionReason() {
        for (ProcessInstanceStep s : [
            SELECT Comments FROM ProcessInstanceStep
            WHERE ProcessInstance.TargetObjectId = :quoteId AND StepStatus = 'Rejected'
            ORDER BY CreatedDate DESC LIMIT 1
        ]) {
            if (String.isNotBlank(s.Comments)) { return s.Comments; }
        }
        String r = quote().Quote_Rejected_Reason__c;
        return String.isBlank(r) ? 'No reason was provided.' : r;
    }

    public class Row {
        public String label { get; set; }
        public String value { get; set; }
        Row(String label, Object value) {
            this.label = label;
            this.value = (value == null || String.valueOf(value) == '') ? '-' : String.valueOf(value);
        }
    }

    public class LineRow {
        public Integer num { get; set; }
        public String product { get; set; }
        public String materialNo { get; set; }
        public String quantity { get; set; }
        public String price { get; set; }
        public String tooling { get; set; }
        public String lineValue { get; set; }
        // UFRS #20 (29-Oct-2026): weight, quality, reference price, mould cost
        public String weight { get; set; }
        public String quality { get; set; }
        public String refPrice { get; set; }
        public String mouldCost { get; set; }
        public String decoTooling { get; set; }
    }

    private Quote q;
    private PgpPriceQuotationController.Quotation doc;

    private Quote quote() {
        if (q == null && quoteId != null) {
            q = [
                SELECT Id, Name, QuoteNumber, Status, CurrencyIsoCode, ExpirationDate, Pricing_Method__c,
                       Account.Name, Opportunity.Name, Sold_to__c, CSR__c, Customer_GST_No__c, LoB__c,
                       Inco_Term__c, Inco_Location__c, toLabel(Payment_Terms__c), Shipping_From__c,
                       Revision_Number__c, Previous_Quote__r.Name, Previous_Quote__r.QuoteNumber,
                       Contact.Name, Submitted_On__c, Description, Opportunity.Estimated_Annual_Volume__c,
                       Quote_Rejected_Reason__c
                FROM Quote WHERE Id = :quoteId
            ];
        }
        return q;
    }

    private PgpPriceQuotationController.Quotation quotation() {
        if (doc == null && quoteId != null) {
            doc = PgpPriceQuotationController.getQuotation(quoteId, 18);
        }
        return doc;
    }

    public Quote getQuote() {
        return quote();
    }

    public String getRevisionText() {
        Quote x = quote();
        Integer rev = x.Revision_Number__c == null ? 1 : x.Revision_Number__c.intValue();
        return rev > 1 ? 'Revision ' + rev + (x.Previous_Quote__r == null ? '' : ' (previous: ' + x.Previous_Quote__r.Name + ')') : 'First offer';
    }

    public List<Row> getDetails() {
        Quote x = quote();
        String validity = x.ExpirationDate == null ? 'Set on approval (+30 days)'
            : Datetime.newInstance(x.ExpirationDate, Time.newInstance(0, 0, 0, 0)).format('dd-MMM-yyyy');
        return new List<Row>{
            new Row('Customer', x.Account?.Name),
            new Row('Customer code (Sold-To)', x.Sold_to__c),
            new Row('Opportunity', x.Opportunity?.Name),
            new Row('Contact', x.Contact?.Name),
            new Row('CSR', x.CSR__c),
            new Row('GST No.', x.Customer_GST_No__c),
            new Row('Line of business', x.LoB__c),
            new Row('Pricing method', x.Pricing_Method__c),
            new Row('Currency', x.get('CurrencyIsoCode')),
            new Row('Incoterm', (x.Inco_Term__c == null ? '' : x.Inco_Term__c) + (x.Inco_Location__c == null ? '' : ' - ' + x.Inco_Location__c)),
            new Row('Payment terms', getPaymentTermLabel()),
            new Row('Annual volume (pcs)', x.Opportunity?.Estimated_Annual_Volume__c == null ? null
                : PgpPriceQuotationController.formatNumber(x.Opportunity.Estimated_Annual_Volume__c)),
            new Row('Shipping from', x.Shipping_From__c),
            new Row('Validity', validity),
            new Row('Revision', getRevisionText())
        };
    }

    public List<LineRow> getLines() {
        List<LineRow> out = new List<LineRow>();
        Integer i = 0;
        List<PgpPriceQuotationController.LineBlock> blocks = quotation().lines;
        // same order as the quotation blocks (LineNumber)
        List<QuoteLineItem> qlis = [
            SELECT Product2.Weight__c, toLabel(Product2.Glass_Type_2__c), Base_Price_PGL__c,
                   Standard_Price_1000_Pcs__c, Glass_Tooling__c, Deco_Tooling__c
            FROM QuoteLineItem WHERE QuoteId = :quoteId ORDER BY LineNumber
        ];
        for (PgpPriceQuotationController.LineBlock b : blocks) {
            LineRow r = new LineRow();
            QuoteLineItem qli = i < qlis.size() ? qlis[i] : null;
            r.num = ++i;
            if (qli != null) {
                r.weight = qli.Product2?.Weight__c == null ? '-' : qli.Product2.Weight__c.stripTrailingZeros().toPlainString();
                r.quality = String.isBlank(qli.Product2?.Glass_Type_2__c) ? '-' : qli.Product2.Glass_Type_2__c;
                Decimal ref = qli.Base_Price_PGL__c != null ? qli.Base_Price_PGL__c : qli.Standard_Price_1000_Pcs__c;
                r.refPrice = ref == null ? '-' : PgpPriceQuotationController.money(ref);
                r.mouldCost = qli.Glass_Tooling__c == null || qli.Glass_Tooling__c == 0 ? '-' : PgpPriceQuotationController.money(qli.Glass_Tooling__c);
                r.decoTooling = qli.Deco_Tooling__c == null || qli.Deco_Tooling__c == 0 ? '-' : PgpPriceQuotationController.money(qli.Deco_Tooling__c);
            }
            r.product = b.title;
            r.materialNo = specValue(b, 'PGP Material Number');
            r.quantity = b.quantity;
            r.price = b.totalPrice;
            r.tooling = b.tooling;
            r.lineValue = b.lineValue;
            out.add(r);
        }
        return out;
    }

    public Boolean getHasTooling() {
        return quotation().hasTooling == true;
    }

    /** Quotation Summary rows - identical to the Quote PDF's end summary (same labels and order). */
    public List<Row> getTotals() {
        PgpPriceQuotationController.Quotation d = quotation();
        List<Row> out = new List<Row>{ new Row('Glass and decoration value', d.goodsValue) };
        if (d.hasTooling == true) {
            out.add(new Row('Development and tooling charges', d.toolingTotal));
        }
        out.add(new Row('Total price before tax', d.netBeforeTax));
        out.add(new Row((String.isBlank(d.taxName) ? 'GST' : d.taxName) + ' at ' + d.gstLabel, d.gstAmount));
        if (d.hasTariff == true) {
            out.add(new Row(d.tariffLabel, d.tariffAmount));
        }
        return out;
    }

    public String getGrandTotal() {
        return quotation().grandTotal;
    }

    /** Amount in words (same as the PDF). */
    public String getAmountInWords() {
        return quotation().totalWords;
    }

    /** Pallet charge shown separately below the total (same as the PDF), only when it applies. */
    public Boolean getHasPalletCharge() {
        return quotation().hasPalletCharge == true;
    }
    public String getPalletChargeTotal() {
        return quotation().palletChargeTotal;
    }

    /** Submitter and comment of the latest approval request. */
    public String getSubmittedBy() {
        List<ProcessInstance> pis = [
            SELECT SubmittedBy.Name, CreatedDate FROM ProcessInstance
            WHERE TargetObjectId = :quoteId ORDER BY CreatedDate DESC LIMIT 1
        ];
        return pis.isEmpty() ? '' : pis[0].SubmittedBy.Name + ' on ' + pis[0].CreatedDate.format('dd-MMM-yyyy, hh:mm a');
    }

    public String getSubmitComment() {
        List<ProcessInstanceStep> steps = [
            SELECT Comments FROM ProcessInstanceStep
            WHERE ProcessInstance.TargetObjectId = :quoteId AND StepStatus = 'Started'
            ORDER BY CreatedDate DESC LIMIT 1
        ];
        return steps.isEmpty() ? null : steps[0].Comments;
    }

    /** Email service address from the custom label (blank label = no buttons, link only). */
    public String getReplyAddress() {
        String a = System.Label.Quote_Approval_Reply_Address;
        return (String.isBlank(a) || a == '-') ? null : a.trim();
    }

    public String getApproveHref() {
        return mailto('APPROVE', 'APPROVED');
    }

    public String getRejectHref() {
        return mailto('REJECT', 'REJECTED');
    }

    /** Recipient of the approval email (the approver), passed in by the template. */
    public Id approverUserId { get; set; }

    /** Pending approval request of the quote (for this approver when known). */
    public String getWorkitemId() {
        List<ProcessInstanceWorkitem> items = [
            SELECT Id, ActorId FROM ProcessInstanceWorkitem
            WHERE ProcessInstance.TargetObjectId = :quoteId AND ProcessInstance.Status = 'Pending'
            ORDER BY CreatedDate DESC
        ];
        for (ProcessInstanceWorkitem w : items) {
            if (approverUserId == null || w.ActorId == approverUserId) {
                return w.Id;
            }
        }
        return items.isEmpty() ? null : items[0].Id;
    }

    /**
     * Pre-filled email: the decision word, a comment line, then a reference block (like the standard
     * Salesforce email approval) that the QuoteApprovalReply handler reads if the subject was changed.
     */
    private String mailto(String verb, String bodyWord) {
        String address = getReplyAddress();
        if (address == null) {
            return null;
        }
        Quote x = quote();
        String subject = verb + ' Quote ' + x.QuoteNumber + ' - ' + x.Name + ' [QA-' + x.Id + ']';
        String nl = '\r\n';
        String requestId = getWorkitemId();
        String body = bodyWord + nl + 'Comments: ' + nl + nl + nl +
            'IMPORTANT: Press Send to ' + verb.toLowerCase() + ' this request.' + nl +
            'Do not edit or delete the text below this line.' + nl + nl +
            'For system use only -' + nl +
            'Quote: ' + x.QuoteNumber + ' - ' + x.Name + nl +
            'Quote ID: ' + x.Id + nl +
            (requestId == null ? '' : 'Approval Request ID: ' + requestId + nl) +
            (approverUserId == null ? '' : 'Approval User ID: ' + approverUserId + nl) +
            'Decision: ' + verb;
        return 'mailto:' + address + '?subject=' + enc(subject) + '&body=' + enc(body);
    }

    /** Lightning link to the quote (the approval can be decided there too). */
    public String getQuoteUrl() {
        return Url.getOrgDomainUrl().toExternalForm() + '/lightning/r/Quote/' + quoteId + '/view';
    }

    /** PDF body for the attachment - the same document as Create Price Quotation. */
    public String getPdfHtml() {
        return PgpQuotationHtml.body(quotation());
    }

    private static String specValue(PgpPriceQuotationController.LineBlock b, String label) {
        if (b.specRows != null) {
            for (List<PgpPriceQuotationController.Cell> row : b.specRows) {
                for (PgpPriceQuotationController.Cell c : row) {
                    if (c.label == label) {
                        return c.value;
                    }
                }
            }
        }
        return '-';
    }

    private static String enc(String s) {
        return EncodingUtil.urlEncode(s, 'UTF-8').replace('+', '%20');
    }
}