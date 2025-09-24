using Microsoft.EntityFrameworkCore;

namespace Restaurant.Models
{
    public class RestaurantContext : DbContext
    {
        public RestaurantContext(DbContextOptions<RestaurantContext> options) : base(options) { }

        public DbSet<MenuItem> MenuItems { get; set; }
        public DbSet<MenuCategory> MenuCategories { get; set; }
        public DbSet<Tax> Taxes { get; set; }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            // MenuItem mapping
            modelBuilder.Entity<MenuItem>(entity =>
            {
                entity.ToTable("menu_items", schema: "restaurant");

                entity.HasKey(m => m.ItemId);

                entity.HasOne(m => m.Category)
                      .WithMany(c => c.MenuItems)
                      .HasForeignKey(m => m.CategoryId)
                      .OnDelete(DeleteBehavior.Restrict);

                entity.HasOne(m => m.Tax)
                      .WithMany(t => t.MenuItems!)
                      .HasForeignKey(m => m.TaxId)
                      .OnDelete(DeleteBehavior.Restrict);
            });

            // MenuCategory mapping
            modelBuilder.Entity<MenuCategory>(entity =>
            {
                entity.ToTable("menu_categories", schema: "restaurant");
                entity.HasKey(c => c.CategoryId);
            });

            // Tax mapping
            modelBuilder.Entity<Tax>(entity =>
            {
                entity.ToTable("taxes", schema: "restaurant");
                entity.HasKey(t => t.TaxId);
            });
        }
    }
}
