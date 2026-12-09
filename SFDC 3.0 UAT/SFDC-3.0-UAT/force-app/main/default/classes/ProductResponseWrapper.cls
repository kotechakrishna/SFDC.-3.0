public class ProductResponseWrapper {
    public String status { get; set; } // 'success' or 'error'
    public String message { get; set; } // Detailed success/error message
    public String productId { get; set; } // Product2 ID if successful
    public String productCode { get; set; } // Original product data from SAP
    
    // Constructor for success response
    public ProductResponseWrapper(String status, String message, String productId, String productCode) {
        this.status = status;
        this.message = message;
        this.productId = productId;
        this.productCode = productCode;
    }
    public ProductResponseWrapper(String status, String message, String productId) {
        this.status = status;
        this.message = message;
        this.productId = productId;
    }

}