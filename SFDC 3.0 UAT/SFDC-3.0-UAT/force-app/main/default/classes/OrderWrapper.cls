public class OrderWrapper {
    
    public Order Order { get; set; }
    
    public class Order {
        public OrderDetailsWrapper OrderDetails { get; set; }
        public List<OrderLineItemWrapper> OrderLineItems { get; set; }

        // Constructor to initialize the line items list
        public Order() {
            OrderDetails = new OrderDetailsWrapper(); // Initialize OrderDetails
            OrderLineItems = new List<OrderLineItemWrapper>(); // Initialize OrderLineItems
        }
    }
    
    public class OrderDetailsWrapper {
        public String Order_type { get; set; }
        public String Sales_org { get; set; }
        public String Dist_channel { get; set; }
        public String Division { get; set; }
        public String Sales_office { get; set; }
        public String Sales_group { get; set; }
        public String Sold_to { get; set; }
        public String Ship_to { get; set; }
        public String Cust_ref_PO { get; set; }
        public Date Cust_ref_PODate { get; set; }
        public String Inco { get; set; }
        public String IncoLoc { get; set; }
        public String Payment_Term { get; set; }
        public String Opp_Code { get; set; }
        public String Opp_Name { get; set; }
        public String Order_Id {get; set;}
        public String Opp_Id {get; set;}
        public Decimal Quantity {get; set;}
        public Decimal Amount {get; set;}
        public string SO_ref_Id {get; set;}
        public string Parent_Ord_Id {get; set;}
        public string Parent_SO_ref_Id {get; set;}
        public string Order_Reason { get; set;}
        public string Order_Status {get; set;}
        public String Shipping_Instructions { get; set; }
        public String Selection_for_Shipping { get; set; }
        public String Shipping_Mark { get; set; }
        public String Notify_Party { get; set; }
        public String Marketing_Notes { get; set; }
        public String Product_Proposal_Items { get; set; }
        public String Additional_Terms { get; set; }
        public String Printed_Doc_Notes_External { get; set; }
        public String Header_Note_1 { get; set; }

        public AttachmentWrapper Attachment { get; set; }
    }
    
    public class OrderLineItemWrapper {
        public ProductWrapper Material { get; set; }
        public Decimal Qty { get; set; }
        public integer POSNR{get; set;}
        public String Plant { get; set; }
        public String Stor_loc { get; set; }
        public Date Sch_date { get; set; }
        public Decimal Amount { get; set; }
        public String Qual_level { get; set; }
        public String OLI_Id {get; set;}
        public String Opp_Code { get; set; }
    }
    
    public class ProductWrapper {
        public String Product_Name { get; set; }
        public String Product_Code { get; set; }
    }
    
    public class AttachmentWrapper {
        public String File_Name { get; set; }
        public String File_Base64 {get; set; }
        public String File_Type { get; set; }
    }
    
    public class OrderResponseWrapper {
    public String status { get; set; } // 'success' or 'error'
    public String message { get; set; } // Detailed success/error message
    public String orderId { get; set; } // order ID if successful
    
        // Constructor for success response
        public OrderResponseWrapper(String status, String message, String OrderId) {
            this.status = status;
            this.message = message;
        }
	}
}