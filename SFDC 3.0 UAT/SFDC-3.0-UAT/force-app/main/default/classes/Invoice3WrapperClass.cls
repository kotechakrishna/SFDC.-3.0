public class Invoice3WrapperClass {
	/*public class InvoiceWrapper {
        public String INVOICE_STATUS { get; set; }
        public String COL_STATUS { get; set; }
        public Decimal INVOICE_AMOUNT { get; set; }
        public Decimal COL_AMT { get;  set; }
        public Date INVOICE_DUE_DATE { get; set; }
        public Date INVOICE_DATE { get; set; }
        public String INVOICE { get; set;}
        public String ORDER_ITEM { get; set;}
        public Date PGI_DATE { get; set; }
        public Decimal DEL_ITEM_QTY { get; set; }
        public String DELIVERY { get; set;}
        public String DEL_STATUS { get; set;}
        
    }*/
    
    
    
    public class InvoiceWrapper {    
        public String Opp_Code{ get; set; }
        public String Opp_Name{ get; set; }
        public String SO_ref_Id{ get; set; }
        public Decimal Cust_ref_PO{ get; set; }
        public String Cust_ref_PODate{ get; set; }
        public String Order_Status{ get; set; }
        public String Order_type{ get; set; }
        public String Opp_Id{ get; set; }
        public String OPP_RECORDTYPE{ get; set; }
        public String Order_Id{ get; set; }
        public List<ORDER_ITEMS> ORDER_ITEMS{ get; set; }
    } 
	public class ORDER_ITEMS{
		public String ORDER_ITEM{ get; set; }
        public String OLI_ID{ get; set; }
		public String MATERIAL_DES{ get; set; }
		public String ITEM_STATUS{ get; set; }
		public Decimal ITEM_QTY{ get; set; }
		public String UOM{ get; set; }
		public Integer ITEM_QTY_BAL{ get; set; }
		public List<DEL_ITEMS> DEL_ITEMS{ get; set; }
	}
	public class DEL_ITEMS{
		public String DELIVERY{ get; set; }
		public String DEL_STATUS{ get; set; }
		public Integer DEL_ITEM{ get; set; }
		public String DEL_ITEM_STATUS{ get; set; }
		public Decimal DEL_ITEM_QTY{ get; set; }
		public String UOM{ get; set; }
		public String PGI_DATE{ get; set; }
		public String INVOICE{ get; set; }
		public String INVOICE_DATE{ get; set; }
		public String INVOICE_DUE_DATE{ get; set; }
		public String INVOICE_STATUS{ get; set; }
		public Decimal INVOICE_AMOUNT{ get; set; }
		//public Integer INVOICE_AMOUNT{ get; set; }
		public String INVOICE_CURR{ get; set; }
        public String COLLECT_STATUS { get; set; }
        public Decimal COLLECT_AMOUNT { get;  set; }  
	}

    
    public class InvoiceResponseWrapper {
    public String status { get; set; } // 'success' or 'error'
    public String message { get; set; } // Detailed success/error message
    public String invoiceId { get; set; } // Invoice ID if successful
    public String invoiceCode { get; set; } // Original invoice data from SAP
    
    // Constructor for success response
    public InvoiceResponseWrapper(String status, String message, String invoiceId, String invoiceCode) {
        this.status = status;
        this.message = message;
        this.invoiceId = invoiceId;
        this.invoiceCode = invoiceCode;
    }
    public InvoiceResponseWrapper(String status, String message, String invoiceId) {
        this.status = status;
        this.message = message;
        this.invoiceId = invoiceId;
    }

}
    
    //Test Json
    /*
	[
  {
    "INVOICE_STATUS": "Not Generated",
    "INVOICE_AMOUNT": 1344.09,
    "INVOICE_DUE_DATE": "2015-09-25",
    "INVOICE_DATE": "2016-10-22",
    "INVOICE": "67d844ee0ae",
    "ORDER_ITEM":"a0HH3000001Lj8WMAS",
    "DELIVERY":"54bhfceu3",
    "DEL_STATUS":"In Progress",
    "PGI_DATE":"2016-10-22",
    "DEL_ITEM_QTY":"100.00"    
  },
  {
    "INVOICE_STATUS": "Not Generated",
    "INVOICE_AMOUNT": 3003.14,
    "INVOICE_DUE_DATE": "2023-08-05",
    "INVOICE_DATE": "2014-09-11",
    "INVOICE": "67d844ee374",
    "ORDER_ITEM":"a0HH3000001Lj8XMAS",
    "DELIVERY":"54bhjvg8",
    "DEL_STATUS":"Completed",
    "PGI_DATE":"2016-10-22",
    "DEL_ITEM_QTY":"150.00"
  }
]
*/
}