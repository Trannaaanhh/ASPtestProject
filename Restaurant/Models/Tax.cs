using Restaurant.Models;
using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

public class Tax
{
    [Key]
    [Column("tax_id")]
    public int TaxId { get; set; }   // ✅ đổi về int

    [Column("name")]
    [Required]
    public string Name { get; set; } = string.Empty;

    [Column("rate")]
    public decimal Rate { get; set; }

    // Navigation property
    public ICollection<MenuItem> MenuItems { get; set; } = new List<MenuItem>();
}
