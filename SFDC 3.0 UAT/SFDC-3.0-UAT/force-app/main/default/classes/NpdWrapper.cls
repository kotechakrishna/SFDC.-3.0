public class NpdWrapper {
	public String Opportunity_Id { get; set; }
    public String OPP_NAME { get; set; }
    public String CUSTOMER_CODE { get; set; }
    public String sales_org { get; set; }
    public String division { get; set; }
    public String Ship_to { get; set; }
    public String Transaction_Type { get; set; }
    public String RFQ_ORD { get; set; }
    public String Stage { get; set; }
    
    public Map<String, Object> getMap() {
        return new Map<String, Object> {
            'Opportunity_Id' => this.Opportunity_Id,
            'RFQ_ORD' => this.RFQ_ORD,
            'Stage' => this.Stage
        };
    }

    
    public class NpdResponseWrapper {
        public String Status { get; set; }
        public String Message { get; set; }
        public String Opportunity_Id { get; set; }

        public NpdResponseWrapper(String status, String message, String opportunityId) {
            this.Status = status;
            this.Message = message;
            this.Opportunity_Id = opportunityId;
        }
    }
}