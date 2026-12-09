public class InvoiceWrapperClass {
	//Change mapping SAP field name for Order 
    public class InvoiceWrapper {    
        public String OPP_CODE { get; set; }	//PGP-0001078-2025
		public String OPP_NAME{ get; set; }	//Test
        public String CONTRACT{get; set;}
		public String SALES_ORDER{ get; set; }	//0010005047
		public String PO_NUMBER{ get; set; }	//12345678
		public String PO_DATE{ get; set; }	//
		public String ORDER_STATUS{ get; set; }//C
		public String ORDER_TYPE{ get; set; }	//ZDOM
		public String OPP_RECORDID{ get; set; }	//006H3000002zcTJIAY
		public String OPP_RECORDTYPE{ get; set; }	//
		public String ORDER_ID{ get; set; }	//a0BH3000000Iv6mMAC
        public String DISTR_CHANNEL{ get; set;} //00
        public String DIVISION{ get; set;} //01
        public List<ORDER_ITEMS> ORDER_ITEMS{ get; set; }
    } 
    //Change mapping SAP field name for Order Item
	public class ORDER_ITEMS{
		public Integer ORDER_ITEM{ get; set; }	//10
        public String OLI_ID {get; set;}
		public String MATERIAL_DES{ get; set; }	//100 ML Cola-EB65-TEST
		public String ITEM_STATUS{ get; set; }	//A
		public Decimal ITEM_QTY{ get; set; }	//20
		public String UOM{ get; set; }	//EA
        public String SALES_ORDER{ get; set; }	//0010219605
		public String SALES_ORDER_OLD{ get; set; }	//0010162718
		public Decimal ITEM_QTY_BAL{ get; set; }	//0
		public String OPP_CODE{ get; set; }	//PGP-0001078-2025
		public String OPP_RECORDID{ get; set; }//006H3000002zcTJIAY
		public String ORDER_ID{ get; set; }//a0BH3000000Iv6mMAC
		public String SALES_ORDER_ID{ get; set; }	//
		public String CUSTOMER_CODE{ get; set; }	//
        public String PLANT{ get; set;}
		public List<DEL_ITEMS> DEL_ITEMS{ get; set; }
	}
    //Change Mapping to Invoice
    //Create new Mapping for Dispatch same as Invoice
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
		public String INVOICE_CURR{ get; set; }
        public String COLLECT_STATUS { get; set; }
        public Decimal COLLECT_AMOUNT { get;  set; }  
	}
// =================
    
    public class InvoiceResponseWrapper {
    public String status { get; set; } // 'success' or 'error'
    public String message { get; set; } // Detailed success/error message
    public String invoiceId { get; set; } // Invoice ID if successful
    public String invoiceCode { get; set; } // Original invoice data from SAP
    
    // Constructor for success response
    public InvoiceResponseWrapper(String status, String message, String invoiceId, String invoiceCode) {
        this.status = status;
        this.message = message; //move to first
        this.invoiceId = invoiceId;
        this.invoiceCode = invoiceCode; // remove this code
    }
    public InvoiceResponseWrapper(String status, String message, String invoiceId) {
        this.status = status;
        this.message = message;
        this.invoiceId = invoiceId;
    }

}
    
//____________________________________
//_______________________________________
    public class InvoiceResponseWrapper1{
        public String SALES_ORDER{ get; set; }
        public String STATUS { get; set; } // 'success' or 'error'
    	public String MESSAGE { get; set; } // Detailed success/error message
        public List<OLI_RESPONSE> OLI_RESPONSES { get; set; } 
    }
    
    public class OLI_RESPONSE{
        public String MATERIAL_DES{ get; set; }
        public String STATUS { get; set; } // 'success' or 'error'
    	public String MESSAGE { get; set; } // Detailed success/error message
        public List<INV_RESPONSE> INV_RESPONSES { get; set; } 
    }
    
    public class INV_RESPONSE{
        public String MATERIAL_DES{ get; set; }
        public String STATUS { get; set; } // 'success' or 'error'
    	public String MESSAGE { get; set; } // Detailed success/error message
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