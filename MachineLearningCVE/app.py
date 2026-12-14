
import streamlit as st
import pandas as pd
import networkx as nx
import matplotlib.pyplot as plt

st.set_page_config(page_title="Cyber Threat Analysis", layout="wide")

st.title("🛡️ Cyber Threat Network Analysis")
st.write("Big Data Analytics for Network Traffic and Threat Detection")

uploaded_file = st.file_uploader("Upload CIC-IDS2017 CSV", type=["csv"])

if uploaded_file is not None:
    try:
        df = pd.read_csv(uploaded_file, nrows=50000, low_memory=False)
        df.columns = df.columns.str.strip()

        st.success("Dataset loaded successfully!")

        st.subheader("Dataset Overview")
        c1, c2 = st.columns(2)
        c1.metric("Rows Analysed", f"{len(df):,}")
        c2.metric("Total Features", len(df.columns))

        label_col = next(
            (c for c in df.columns if c.lower() == "label"), None
        )

        if label_col:
            st.subheader("Traffic Classification")
            counts = df[label_col].fillna("Unknown").astype(str).value_counts()
            st.bar_chart(counts)

            st.write("Traffic label counts")
            st.dataframe(counts.rename("Count"))


        port_col = next(
            (c for c in df.columns
             if c.strip().lower() == "destination port"),
            None
        )

        if label_col and port_col:
            st.subheader("Traffic Relationship Graph")

            graph_df = df[[label_col, port_col]].dropna().copy()
            graph_df[port_col] = graph_df[port_col].astype(str)

            top_ports = (
                graph_df[port_col].value_counts().head(12).index
            )
            graph_df = graph_df[
                graph_df[port_col].isin(top_ports)
            ]

            G = nx.Graph()

            for _, row in graph_df.iterrows():
                label = str(row[label_col])
                port = str(row[port_col])

                G.add_node(label, kind="label")
                G.add_node(port, kind="port")
                G.add_edge(label, port)

            pos = nx.spring_layout(G, seed=42)

            fig, ax = plt.subplots(figsize=(12, 7))
            labels = [
                n for n, d in G.nodes(data=True)
                if d["kind"] == "label"
            ]
            ports = [
                n for n, d in G.nodes(data=True)
                if d["kind"] == "port"
            ]

            nx.draw_networkx_edges(
                G, pos, ax=ax, alpha=0.35
            )
            nx.draw_networkx_nodes(
                G, pos, nodelist=labels,
                node_color="tomato", node_size=1100, ax=ax
            )
            nx.draw_networkx_nodes(
                G, pos, nodelist=ports,
                node_color="skyblue", node_size=650, ax=ax
            )
            nx.draw_networkx_labels(
                G, pos, ax=ax, font_size=8
            )

            ax.set_title("Attack Labels and Destination Ports")
            ax.axis("off")
            st.pyplot(fig)
            plt.close(fig)

            st.caption(
                "Red nodes represent traffic labels; blue nodes "
                "represent destination ports. Edges show observed "
                "label-port relationships in the analysed sample."
            )
        else:
            st.warning(
                "Destination Port or Label column was not found."
            )

        st.subheader("Dataset Preview")
        st.dataframe(df.head(10))

    except Exception as e:
        st.error(f"Could not read the dataset: {e}")

else:
    st.info("Upload a CIC-IDS2017 CSV file to begin.")
