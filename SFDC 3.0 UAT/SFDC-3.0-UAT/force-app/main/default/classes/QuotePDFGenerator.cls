public class QuotePDFGenerator implements Queueable, Database.AllowsCallouts {
    public Id quoteId;
    public String templateType;
    
    public QuotePDFGenerator(Id qId, String templateType) {
        this.quoteId = qId;
        this.templateType = templateType;
    }
    
    public void execute(QueueableContext ctx) {
        PageReference pdfPage;
        // Prepare the VF page reference
        if(this.templateType == 'US'){
            pdfPage = Page.QuoteTemplatePDFUS;    
        }else{
            pdfPage = Page.QuoteTemplatePDF;
        }
        pdfPage.getParameters().put('id', quoteId);
        
        // Render PDF asynchronously
        Blob pdfBlob;
        if (Test.isRunningTest()) { pdfBlob = Blob.valueOf('Mock PDF Content');} else { pdfBlob = pdfPage.getContentAsPDF(); }
        
        // Insert into custom QuoteDocument object
        QuoteDocument qd = new QuoteDocument();
        qd.QuoteId = quoteId;
        qd.Document = pdfBlob;
        insert qd;
    }
}