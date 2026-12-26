import pandas as pd
import plotly.express as px
import streamlit as st

st.set_page_config(page_title="Zippto night delivery", layout="wide")
NIGHT = "Night (00-04)"
COLORS = {NIGHT: "#EA580C", "Day (04-24)": "#1D4E89", "control": "#8CB4E1", "free_delivery": "#EA580C"}

@st.cache_data
def load():
    return pd.read_parquet("dashboard_data.parquet")

def metrics(d):
    n = len(d)
    if n == 0:
        return dict(Orders=0, GMV=0, AOV=None, margin=None, repeat=None, ontime=None)
    per_customer = d.groupby("customer").size()
    return dict(Orders=n, GMV=d.gmv.sum(), AOV=d.gmv.mean(), margin=d.order_cm.mean(),
                repeat=(per_customer >= 2).mean(), ontime=d.on_time_flag.mean())

def money(v):
    return "-" if v is None else ("-" if v < 0 else "") + f"₹{abs(v):.2f}"

def cards(d):
    m = metrics(d)
    f = lambda v, s: "-" if v is None else s.format(v)
    c = [*st.columns(3), *st.columns(3)]
    c[0].metric("Total orders", f"{m['Orders']:,}")
    c[1].metric("Total GMV", f"₹{m['GMV'] / 1e7:.2f} Cr")
    c[2].metric("AOV", f(m["AOV"], "₹{:.2f}"))
    c[3].metric("Margin per order", money(m["margin"]))
    c[4].metric("Repeat rate", f(m["repeat"], "{:.2%}"))
    c[5].metric("On-time %", f(m["ontime"], "{:.2%}"))

def table(d, by):
    rows = []
    for key, g in d.groupby(by):
        m = metrics(g)
        rows.append({by: key, "Orders": m["Orders"], "GMV (₹)": round(m["GMV"]), "AOV (₹)": round(m["AOV"], 2),
                     "Margin per order (₹)": round(m["margin"], 2), "Repeat rate %": round(m["repeat"] * 100, 2),
                     "On-time %": round(m["ontime"] * 100, 2)})
    st.dataframe(pd.DataFrame(rows), hide_index=True, width="stretch")

def chart(fig):
    fig.update_layout(height=360, margin=dict(l=10, r=10, t=50, b=10), legend_title_text="")
    st.plotly_chart(fig, width="stretch")

data = load()
st.sidebar.title("⚡ Zippto")
page = st.sidebar.radio("Page", ["Executive overview", "Night margin leakage", "Free delivery experiment"])
st.sidebar.caption("Leave a filter empty to include everything.")
d = data
for col, label in [("city", "City"), ("hour_band", "Hour band"), ("week_label", "Week"), ("experiment_group", "Experiment group")]:
    if page == "Free delivery experiment" and col == "hour_band":
        continue
    pick = st.sidebar.multiselect(label, sorted(data[col].unique()))
    if pick:
        d = d[d[col].isin(pick)]

st.title(page)
if d.empty:
    st.info("No orders match these filters.")
    st.stop()

if page == "Executive overview":
    cards(d)
    a, b = st.columns(2)
    with a:
        g = d.groupby(["city", "hour_band"], as_index=False).order_cm.mean()
        chart(px.bar(g, x="city", y="order_cm", color="hour_band", barmode="group", color_discrete_map=COLORS,
                     title="Margin per order: day v night", labels={"order_cm": "₹ per order", "city": ""}, text_auto=".2f"))
    with b:
        g = d.groupby("week_label", as_index=False).order_cm.mean()
        chart(px.line(g, x="week_label", y="order_cm", markers=True, title="Margin per order by week",
                      labels={"order_cm": "₹ per order", "week_label": ""}))
    st.subheader("Drill-down")
    city = st.selectbox("City (pick one to see its stores)", ["All cities"] + sorted(d.city.unique()))
    if city == "All cities":
        table(d, "city")
    else:
        store = st.selectbox("Store (pick one to see its days)", ["All stores"] + sorted(d[d.city == city].store_id.unique()))
        if store == "All stores":
            table(d[d.city == city], "store_id")
        else:
            table(d[d.store_id == store], "order_date")

elif page == "Night margin leakage":
    st.caption("Since launch (28 September 2026). Margin includes the night store cost.")
    since = d[d.order_date.astype(str) >= "2026-09-28"]
    night = since[since.hour_band == NIGHT]
    if night.empty:
        st.info("No night orders since launch match these filters.")
        st.stop()
    cards(night)
    st.metric("Night margin total", f"-₹{abs(night.order_cm.sum()):,.0f}" if night.order_cm.sum() < 0 else f"₹{night.order_cm.sum():,.0f}")
    a, b = st.columns([2, 1])
    with a:
        g = night.groupby("city", as_index=False).order_cm.mean().sort_values("order_cm", ascending=False)
        chart(px.bar(g, x="order_cm", y="city", orientation="h", title="Night margin per order by city",
                     labels={"order_cm": "₹ per order", "city": ""}, text_auto=".2f", color_discrete_sequence=["#EA580C"]))
    with b:
        g = since.groupby("hour_band", as_index=False).size()
        chart(px.pie(g, names="hour_band", values="size", hole=0.55, title="Orders by hour band",
                     color="hour_band", color_discrete_map=COLORS))
    heat = night.pivot_table(index="city", columns="week_label", values="order_cm", aggfunc="sum")
    chart(px.imshow(heat / 1000, text_auto=".1f", aspect="auto", title="Total night margin, city by week (₹ thousand)",
                    color_continuous_scale=["#C2410C", "#FDBA74", "#FFF7ED"], labels=dict(x="", y="", color="₹ '000")))

else:
    st.error("Stop free night delivery: it loses ₹24.60 more per order, and its order lift fell from 37% to 0% in 8 weeks.")
    e = d[(d.hour_band == NIGHT) & d.experiment_group.isin(["control", "free_delivery"])]
    st.caption("Night orders only. Control pays a ₹25 night fee; free delivery pays ₹0. Groups: 20,902 and 21,098 users.")
    if e.empty:
        st.info("No experiment orders match these filters.")
        st.stop()
    g = e.groupby("experiment_group", as_index=False).agg(margin=("order_cm", "mean"), aov=("gmv", "mean"),
                                                          orders=("gmv", "size"), total=("order_cm", "sum"))
    for col, (y, title, fmt) in zip(st.columns(3), [("margin", "Margin per order (₹)", ".2f"), ("aov", "AOV (₹)", ".2f"), ("orders", "Night orders", ",")]):
        with col:
            chart(px.bar(g, x="experiment_group", y=y, color="experiment_group", color_discrete_map=COLORS,
                         title=title, text_auto=fmt, labels={"experiment_group": "", y: ""}).update_layout(showlegend=False))
    w = e.groupby(["week_label", "experiment_group"], as_index=False).size()
    chart(px.line(w, x="week_label", y="size", color="experiment_group", markers=True, color_discrete_map=COLORS,
                  title="Night orders by week: the lift fades", labels={"size": "Orders", "week_label": ""}))
    st.dataframe(g.rename(columns={"experiment_group": "Group", "margin": "Margin per order (₹)", "aov": "AOV (₹)",
                                   "orders": "Night orders", "total": "Total night margin (₹)"}).round(2), hide_index=True, width="stretch")
